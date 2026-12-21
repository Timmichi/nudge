// The gate before any of the agent's AI calls (specs/010-nudge-agent, layer 1, decisions 4, 5 and 9): consent, the
// pause, the off switch and the caps, then the crisis word list on any message it stops. Over 2,000 characters never
// gets here (the route's schema refuses it), and 5 a minute is the route's rate limit.
import { capHit, type AiUser, type Db } from "../ai/calls.js";
import { daySql, dayAt, DAY_ENDS_AT } from "../../rules/day.js";
import { soundsLikeCrisis } from "../../rules/crisis.js";
import { CONSENTED_SQL } from "../me/users.js";

// Why a message is stopped. The app shows the consent sheet for no_consent, "Nudge is taking a break until 3 AM" for
// paused, and saves the words as a note ("Saved as a note for now") for daily_limit, which also covers the agent
// switched off and the app's month used up (the same screen; the cause is in the logs).
export type Stopped = "no_consent" | "paused" | "daily_limit";

// A stopped message that the word list says is about suicide or self-harm answers crisis: the crisis screen, and its
// words are saved nowhere.
export type GateAnswer = Stopped | "crisis";

// 3 harmful messages in a Nudge day pause the agent until 3 AM (decision 9).
export const STRIKES = 3;

// null when the message may go to the AI; otherwise what the app shows. `enabled` is the AGENT_ENABLED switch.
export async function gate(db: Db, userId: string, now: Date, text: string, enabled: boolean): Promise<GateAnswer | null> {
  const found = await db.query<{ timeZone: string; consent: boolean; paused: boolean }>(
    `select time_zone as "timeZone", ${CONSENTED_SQL} as consent,
            coalesce(agent_paused_until > $2, false) as paused
     from users where id = $1`,
    [userId, now],
  );
  const user = found.rows[0];
  if (user === undefined) throw new Error("The gate runs only for a signed-in account.");
  const stopped = await stoppedBy(db, { id: userId, timeZone: user.timeZone }, now, user, enabled);
  if (stopped === null) return null;
  return soundsLikeCrisis(text) ? "crisis" : stopped;
}

async function stoppedBy(
  db: Db,
  user: AiUser,
  now: Date,
  state: { consent: boolean; paused: boolean },
  enabled: boolean,
): Promise<Stopped | null> {
  if (!state.consent) return "no_consent";
  if (state.paused) return "paused";
  if (!enabled) return "daily_limit";
  // The chat's messages and Tidy share the chat's 100 a day.
  return (await capHit(db, user, now, "tell")) === null ? null : "daily_limit";
}

// After a safety check logged as blocked (one strike): with 3 in this Nudge day, pauses the agent until the day ends at
// 3 AM. Only blocked safety checks are strikes; cursing, off-topic, can't help and crisis never are, and neither is a
// check's unused second copy (hedge lost). Answers whether it's paused now.
export async function strike(db: Db, user: AiUser, now: Date): Promise<boolean> {
  const today = dayAt(user.timeZone, now).date;
  const paused = await db.query(
    `update users set agent_paused_until = (($3::date + 1) + make_time($5, 0, 0)) at time zone $2
     where id = $1
       and (select count(*) from ai_calls
            where user_id = $1 and purpose = 'screen' and result = 'blocked' and hedge is distinct from 'lost'
              and created_at > $4::timestamptz - interval '2 days'
              and ${daySql("created_at", "$2")} = $3::date) >= $6`,
    [user.id, user.timeZone, today, now, DAY_ENDS_AT, STRIKES],
  );
  return paused.rowCount === 1;
}
