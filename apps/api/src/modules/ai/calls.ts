// The AI's caps and its log (specs/006-nudges "The nightly job and the AI"; nudge-rebuild-spec section 5): every call
// is one row in ai_calls with its exact cost, and a call over a cap is logged as capped and never sent.
import type pg from "pg";
import { todayFor, daySql } from "../../rules/day.js";

export type Db = Pick<pg.Pool, "query">; // a pool, or a client inside a transaction

export const MODEL = "claude-haiku-5-5";

// Dollars per million tokens, from https://platform.claude.com/docs/en/about-claude/pricing (read 2026-12-20): Claude
// Haiku 5.5 is $0.10 in and $0.50 out for a prompt of up to 100,000 tokens, $0.50 and $2.50 for a longer one (the
// whole request at the higher prices); a prompt cache write (5 minutes) is $0.125 or $0.625, a cache read $0.01 or
// $0.05. Strings, so the cost is worked out exactly in Postgres, never as a float.
const PRICES = {
  upTo100k: { input: "0.10", output: "0.50", cacheWrite: "0.125", cacheRead: "0.01" },
  over100k: { input: "0.50", output: "2.50", cacheWrite: "0.625", cacheRead: "0.05" },
};
const LONG_PROMPT = 100_000;

// The prices for a call with this many tokens in: the whole request at the higher prices past 100,000. Also the chat
// inspector's, for a staging message, whose ai_calls row it can't read.
export const pricesFor = (inputTokens: number): { input: string; output: string; cacheWrite: string; cacheRead: string } =>
  inputTokens > LONG_PROMPT ? PRICES.over100k : PRICES.upTo100k;

// 40 calls per account a Nudge day (nightly nudges, rerolls and Text drafts together, back at 3 AM), 100 chat messages
// of its own (Tidy counted in them; talk first, spec 010 "Decided", 2026-12-20), 100 of Notes' reading call of its own
// (spec 015, "Limits"), and 20,000 a month for the whole app (a calendar month in UTC, as Anthropic's own spend limit
// counts it).
export const DAILY_CAP = 40;
export const CHAT_DAILY_CAP = 100;
export const READ_DAILY_CAP = 100;
export const MONTHLY_CAP = 20_000;

export type Purpose = "nightly_nudges" | "reroll" | "text_draft" | "tell" | "tidy" | "screen" | "read_lines" | "look_up";
// The calls with a day's count of their own: the chat's (tell, the calls asking for look-ups, and Tidy) and Notes' reading call. The rest share the 40.
const OWN_DAY: { purposes: Purpose[]; cap: number }[] = [
  { purposes: ["tell", "look_up", "tidy"], cap: CHAT_DAILY_CAP },
  { purposes: ["read_lines"], cap: READ_DAILY_CAP },
];
// off_topic, cannot_help and crisis are the agent's answers (specs/010-nudge-agent); blocked is a safety check that
// found the message harmful, one strike toward the pause.
export type CallResult =
  | "ok"
  | "failed"
  | "refused"
  | "bad_answer"
  | "capped"
  | "off_topic"
  | "cannot_help"
  | "crisis"
  | "blocked";

// The calls that count towards a cap: Anthropic answered (and charged for it), whatever the answer was. A failed
// call (an outage, a timeout) and a capped one cost nothing and don't count. The safety check beside a message is
// logged with its cost but never counts: one message is one call
// (specs/010-nudge-agent, decision 4), and one more for each round of look-ups. Nor does a request to Voyage AI
// (embed, voyage.ts), which isn't Anthropic's.
const COUNTED =
  "result in ('ok', 'refused', 'bad_answer', 'off_topic', 'cannot_help', 'crisis') and purpose not in ('screen', 'embed')";

export interface AiUser {
  id: string;
  timeZone: string;
}

// The cap a call of this purpose for this user now would go over: the user's day for its kind (the chat's 100, the reading call's 100 or the
// other 40, back at 3 AM) or the app's month; null for none. Two calls at once can both pass at 39; at most a call or two over is fine for a cost guard, and the Anthropic
// Console's monthly spend limit is the hard stop behind it.
export type Cap = "day" | "month";
export async function capHit(db: Db, user: AiUser, now: Date, purpose: Purpose): Promise<Cap | null> {
  const own = OWN_DAY.find((group) => group.purposes.includes(purpose));
  // Counted with this call: its own group's purposes, or every purpose outside the groups.
  const [purposes, inGroup] = own === undefined ? [OWN_DAY.flatMap((group) => group.purposes), false] : [own.purposes, true];
  const counts = await db.query<{ today: number; month: number }>(
    // Each count has its own window, since a Nudge day can start in the month before. The day's looks back two days at
    // most (a Nudge day is never longer), so it reads one user's recent rows.
    `with since as (
       select $3::timestamptz - interval '2 days' as day,
              date_trunc('month', $3::timestamptz at time zone 'UTC') at time zone 'UTC' as month
     )
     select
       count(*) filter (where user_id = $1 and created_at > since.day
                        and ${daySql("created_at", "$2")} = $4::date
                        and (purpose = any($5)) = $6)::int as today,
       count(*) filter (where created_at >= since.month)::int as month
     from ai_calls, since
     where ${COUNTED} and created_at >= least(since.day, since.month)`,
    [user.id, user.timeZone, now, todayFor(user, now).date, purposes, inGroup],
  );
  const row = counts.rows[0];
  if (row === undefined) throw new Error("A count always returns one row.");
  return row.month >= MONTHLY_CAP ? "month" : row.today >= (own?.cap ?? DAILY_CAP) ? "day" : null;
}

export interface Call {
  userId: string;
  purpose: Purpose;
  // The prompt's tokens as the SDK counts them (usage): read fresh, and for a call with prompt caching (tell), written
  // to and read from the cache, each at its own price. ai_calls keeps the whole prompt's tokens.
  inputTokens: number;
  cacheWriteTokens?: number | undefined;
  cacheReadTokens?: number | undefined;
  outputTokens: number;
  result: CallResult;
  // A text_draft call's bubble and the app's actionId (specs/007-hold-drop), so drafts count per bubble and a resend is
  // recognised; required on one, empty on every other call.
  draft?: { bubbleId: string; actionId: string } | undefined;
  // A message's actionId (tell, and the safety check beside it), so a resend is recognised.
  actionId?: string | undefined;
  // What was sent and answered, kept 14 days for debugging (specs/010-nudge-agent, decision 10); never for tidy or
  // crisis.
  words?: { input: string; output: string | null } | undefined;
  // Milliseconds from sending the request to having the whole answer, or to giving up on a failed one (askOnce).
  // Left out for a capped call, which is never sent.
  durationMs?: number | undefined;
  // A safety check that went out twice (screenOnce): won on the copy whose answer was used, lost on the other.
  hedge?: "won" | "lost" | undefined;
  // What a look_up call's look-ups were and gave back, never a word searched for or found (logged past the 14 days).
  lookups?: LookupLog[] | undefined;
}

// One look-up as it's logged: which tool, how many words it searched for, which friends (ids, or "all"), how much came
// back, how long it took, and whether it ran.
export interface LookupLog {
  tool: string;
  words: number;
  friend: string[] | "all";
  found: number;
  chars: number;
  ms: number;
  ok: boolean;
}

// Logs one call with its cost in dollars: tokens times the price per million, exact (numeric), with no trailing zeros.
// An account deleted while its call was out still has the call logged, with no owner, so it counts towards the month.
export async function logCall(db: Db, call: Call, now: Date): Promise<void> {
  const [written, read] = [call.cacheWriteTokens ?? 0, call.cacheReadTokens ?? 0];
  const price = pricesFor(call.inputTokens + written + read);
  await db.query(
    `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at, bubble_id,
                           action_id, input_text, output_text, duration_ms, hedge, lookups)
     values ((select id from users where id = $1), $2, $3, $4::int + $15::int + $17::int, $5::int,
             trim_scale(($4::int * $6::numeric + $5::int * $7::numeric + $15::int * $16::numeric + $17::int * $18::numeric)
                        / 1000000), $8, $9,
             (select id from bubbles where id = $10::uuid), $11::uuid,
             -- An account deleted while its call was out keeps no words (ai_calls_words).
             (select $12::text from users where id = $1), (select $13::text from users where id = $1), $14::int, $19, $20::jsonb)`,
    [
      call.userId,
      call.purpose,
      MODEL,
      call.inputTokens,
      call.outputTokens,
      price.input,
      price.output,
      call.result,
      now,
      call.draft?.bubbleId ?? null,
      call.draft?.actionId ?? call.actionId ?? null,
      call.words?.input ?? null,
      call.words?.output ?? null,
      call.durationMs ?? null,
      written,
      price.cacheWrite,
      read,
      price.cacheRead,
      call.hedge ?? null,
      call.lookups === undefined ? null : JSON.stringify(call.lookups),
    ],
  );
}

// How long a call's words are kept for debugging (specs/010-nudge-agent, decision 10).
export const WORDS_KEPT_DAYS = 14;

// Empties the words of every call made 14 days or more before `now`; the call's facts stay. Run by the hourly wipe, so
// words go within the hour they turn 14 days old. Answers how many calls it emptied.
export async function forgetOldWords(db: Db, now: Date): Promise<number> {
  const cleared = await db.query(
    `update ai_calls set input_text = null, output_text = null
     where (input_text is not null or output_text is not null)
       and created_at <= $1::timestamptz - make_interval(days => $2)`,
    [now, WORDS_KEPT_DAYS],
  );
  return cleared.rowCount ?? 0;
}
