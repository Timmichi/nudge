import { randomUUID } from "node:crypto";
import Anthropic from "@anthropic-ai/sdk";
import type { Message, MessageCreateParamsNonStreaming } from "@anthropic-ai/sdk/resources/messages";
import pg from "pg";
import { afterAll, beforeEach, describe, expect, it } from "vitest";
import { anthropicFrom, writeNudges, type Ai, type FriendToWrite } from "../../src/modules/ai/nudges.js";
import { NO_NOTES } from "../../src/modules/notes/for-ai.js";

// Nudge's words for rhythm nudges (specs/006-nudges "The nightly job and the AI"): Anthropic is faked, ai_calls is the
// real table. The calls happen in March 2031, which only the AI tests use and each test clears first, so the
// app-wide monthly count starts at 0.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });
// Fri Mar 14 2031, 3 PM in New York.
const NOW = new Date("2031-03-14T19:00:00Z");

const clearMonths = () =>
  pool.query("delete from ai_calls where created_at >= '2031-03-01' and created_at < '2031-04-01'");
beforeEach(clearMonths);
afterAll(async () => {
  await clearMonths();
  await pool.end();
});

async function newUser(): Promise<{ id: string; timeZone: string }> {
  const id = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [id]);
  return { id, timeZone: "America/New_York" };
}

// `count` calls already made at `at` by this user.
const made = (userId: string, count: number, result: string, at: string) =>
  pool.query(
    `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, created_at)
     select $1, 'nightly_nudges', 'claude-haiku-5-5', 1500, 400, 0.00035, $2, $3 from generate_series(1, $4)`,
    [userId, result, at, count],
  );

interface Logged {
  result: string;
  input_tokens: number;
  output_tokens: number;
  cost: string;
}
const loggedFor = async (userId: string): Promise<Logged[]> =>
  (
    await pool.query<Logged>(
      "select result, input_tokens, output_tokens, cost_usd::text as cost from ai_calls where user_id = $1",
      [userId],
    )
  ).rows;

const noah: FriendToWrite = {
  shortName: "Noah",
  rhythmDays: 7,
  dueOn: "2031-03-15",
  recent: [{ title: "Send that playlist", countsAs: "text", outcome: "done" }],
  notes: NO_NOTES,
};
const sam: FriendToWrite = { shortName: "Sam K.", rhythmDays: 30, dueOn: "2031-03-20", recent: [], notes: NO_NOTES };
// What the hand-written list gives a friend with none of its nudges in their last 10 (fallbacks.ts: the first one),
// and the one after it in turn.
const fromList = { text: "Send them a photo from your day", details: "", countsAs: "text" };
const nextFromList = { text: "Call just to hear how they are", details: "", countsAs: "call" };
const tooLong = { text: "Send Noah the playlist from the road trip!", details: "", countsAs: "text" }; // 42 characters

// Anthropic, faked: answers `reply` (or throws it, or works it out from what was sent), and keeps what it was sent and what was reported to Sentry.
function fakeAnthropic(reply: Message | Error | ((request: MessageCreateParamsNonStreaming) => Message)): { ai: Ai; sent: MessageCreateParamsNonStreaming[]; reported: string[] } {
  const sent: MessageCreateParamsNonStreaming[] = [];
  const reported: string[] = [];
  const ai: Ai = {
    ask: (request) => {
      sent.push(request);
      return reply instanceof Error ? Promise.reject(reply) : Promise.resolve(typeof reply === "function" ? reply(request) : reply);
    },
    report: (problem, reason, tags) => reported.push(`${problem}: ${reason} [${tags?.anthropic_reason ?? ""}]`),
  };
  return { ai, sent, reported };
}

// Anthropic's server, faked at the network: a streamed answer (Server-Sent Events) of `text`, ending with
// `stopReason`, 1,500 tokens in and 400 out. The real SDK reads it.
function streamed(text: string, stopReason: string): typeof globalThis.fetch {
  const start = { id: "msg_test", type: "message", role: "assistant", model: "claude-haiku-5-5", content: [] };
  const events = [
    { type: "message_start", message: { ...start, stop_reason: null, usage: { input_tokens: 1500, output_tokens: 1 } } },
    { type: "content_block_start", index: 0, content_block: { type: "text", text: "" } },
    { type: "content_block_delta", index: 0, delta: { type: "text_delta", text } },
    { type: "content_block_stop", index: 0 },
    { type: "message_delta", delta: { stop_reason: stopReason, stop_sequence: null }, usage: { output_tokens: 400 } },
    { type: "message_stop" },
  ];
  const body = events.map((e) => `event: ${e.type}\ndata: ${JSON.stringify(e)}\n\n`).join("");
  return () => Promise.resolve(new Response(body, { headers: { "content-type": "text/event-stream" } }));
}

// The spec's worked example: 1,500 tokens in and 400 out.
const message = (answer: unknown, stopReason: Message["stop_reason"] = "end_turn"): Message =>
  ({
    id: "msg_test",
    type: "message",
    role: "assistant",
    model: "claude-haiku-5-5",
    content: [{ type: "text", text: typeof answer === "string" ? answer : JSON.stringify(answer), citations: null }],
    stop_reason: stopReason,
    stop_sequence: null,
    usage: { input_tokens: 1500, output_tokens: 400 },
  }) as Message;

const coffee = { text: "Grab a coffee together", details: "Somewhere near his work.", countsAs: "meet_up" };

describe("writeNudges", () => {
  // Break: using the first nudge without the checks (a 41-character title reaches a bubble), or mixing up friends.
  it("use each friend's first nudge that passes, and log the call with its exact cost", async () => {
    const user = await newUser();
    const anthropic = fakeAnthropic(
      message({
        friends: [
          { friend: 2, nudges: [{ text: "Call to hear about the new job", details: "", countsAs: "call" }] },
          { friend: 1, nudges: [tooLong, coffee] },
        ],
      }),
    );
    const written = await writeNudges(anthropic.ai, pool, user, [noah, sam], NOW);
    expect(written).toEqual({
      result: "ok",
      nudges: [coffee, { text: "Call to hear about the new job", details: "", countsAs: "call" }],
    });
    // Spec: $0.10 and $0.50 per million tokens, so 1,500 in and 400 out is $0.00035.
    expect(await loggedFor(user.id)).toEqual([{ result: "ok", input_tokens: 1500, output_tokens: 400, cost: "0.00035" }]);
  });

  // Question B. Break: sending the whole friend (a surname, a birthday) or more than the last 10 bubbles.
  it("send only a friend's short name, rhythm, due day and last 10 bubbles", async () => {
    const user = await newUser();
    const anthropic = fakeAnthropic(message({ friends: [] }));
    const bubble = { title: "Send that playlist", countsAs: "text" as const, outcome: "done" };
    const withMore = { ...noah, lastName: "Park", birthday: { month: 3, day: 2 }, recent: Array(12).fill(bubble) };
    await writeNudges(anthropic.ai, pool, user, [withMore], NOW);
    const sentContent = anthropic.sent[0]?.messages[0]?.content;
    expect(typeof sentContent === "string" ? JSON.parse(sentContent) : sentContent).toEqual({
      friends: [{ friend: 1, name: "Noah", rhythm: "every 7 days", due: "Sat Mar 15", recent: Array(10).fill(bubble) }],
    });
  });

  // Spec 010, decision 11: phone numbers and emails are stripped from everything sent. One set of markers a call, so a
  // number in a title and in a note is the same one. A nudge holding a marker is never used, however it's written.
  // Break: a title, a name or a note sent as typed, or "[phone 1]" in a bubble.
  it("hide phone numbers and emails in names, titles and notes, and never use a nudge with a marker", async () => {
    const user = await newUser();
    const ring = { text: "Ring [phone 1]", details: "", countsAs: "call" };
    const write = { text: "Send a photo", details: "To [Email 1].", countsAs: "text" };
    const anthropic = fakeAnthropic(message({ friends: [{ friend: 1, nudges: [ring, write, coffee] }, { friend: 2, nudges: [ring, write] }] }));
    const title = "Call Noah on (415) 555-0132";
    const about = { ...noah, recent: [{ title, countsAs: "call" as const, outcome: "done" }], notes: { ...NO_NOTES, facts: ["His mom is on (415) 555-0188, Noah on (415) 555-0132"] } };
    const named = { ...sam, shortName: "Sam sam@example.com" };
    expect((await writeNudges(anthropic.ai, pool, user, [about, named], NOW)).nudges).toEqual([coffee, fromList]);
    const sent = JSON.stringify(anthropic.sent[0]?.messages);
    expect(sent).toContain("Call Noah on [phone 1]");
    expect(sent).toContain("His mom is on [phone 2], Noah on [phone 1]");
    expect(sent).toContain('\\"name\\":\\"Sam\\"');
    expect([sent.includes("555"), sent.includes("example.com")]).toEqual([false, false]);
  });

  // Spec 010, decision 11: a name goes without the number saved in it. Two friends who are then both "Lena" are told
  // apart by their number in the call, in their notes too. Break: "Lena [phone 1]" sent, so a nudge that copies the name
  // is skipped for one from the list; or one Lena given the other's nudge.
  it("keep a nudge that copies the name of a friend saved with a number, and tell two Lenas apart", async () => {
    const lena = { ...noah, shortName: "Lena 415 555 0142", notes: { ...NO_NOTES, facts: ["Plays tennis"] } };
    const other = { ...noah, shortName: "Lena", notes: { ...NO_NOTES, facts: ["Likes ramen"] } };
    const texts = (request: MessageCreateParamsNonStreaming) => (request.messages[0]?.content as { text: string }[]).map((part) => part.text);
    const anthropic = fakeAnthropic((request) => {
      const { friends } = JSON.parse(texts(request)[0] ?? "") as { friends: { friend: number; name: string }[] };
      const about = (n: number) => ({ text: `Call ${friends[n - 1]?.name ?? ""}`, details: `For friend ${String(n)}`, countsAs: "call" });
      return message({ friends: [2, 1].map((n) => ({ friend: n, nudges: [about(n)] })) });
    });
    const { nudges } = await writeNudges(anthropic.ai, pool, await newUser(), [lena, other], NOW);
    expect(nudges.map((n) => [n.text, n.details])).toEqual([["Call Lena", "For friend 1"], ["Call Lena", "For friend 2"]]);
    const [, first, second] = anthropic.sent.flatMap(texts);
    expect(first).toMatch(/friend="Lena \(friend 1\)"[^]*Plays tennis/);
    expect(second).toMatch(/friend="Lena \(friend 2\)"[^]*Likes ramen/);
  });

  // Break: reading the answer without checking for a refusal, or retrying it.
  it("fall back to the list on a refusal, which is logged and charged", async () => {
    const user = await newUser();
    const written = await writeNudges(fakeAnthropic(message("", "refusal")).ai, pool, user, [sam], NOW);
    expect(written).toEqual({ result: "refused", nudges: [fromList] });
    expect(await loggedFor(user.id)).toEqual([
      { result: "refused", input_tokens: 1500, output_tokens: 400, cost: "0.00035" },
    ]);
  });

  // Break: trusting an answer cut off at max_tokens or one that isn't the shape asked for (a crash, or no nudge), or
  // logging as ok an answer with no nudge that passes.
  it("fall back to the list on a bad answer", async () => {
    const user = await newUser();
    const bad = [
      message('{"friends": [', "max_tokens"),
      message({ friends: [{ friend: 1 }] }),
      message({ friends: [{ friend: 1, nudges: [tooLong] }] }),
    ];
    for (const answer of bad) {
      expect(await writeNudges(fakeAnthropic(answer).ai, pool, user, [sam], NOW)).toEqual({
        result: "bad_answer",
        nudges: [fromList],
      });
    }
    expect((await loggedFor(user.id)).map((row) => row.result)).toEqual(["bad_answer", "bad_answer", "bad_answer"]);
  });

  // Break: letting Anthropic's error escape (the night stops for everyone), charging a call that failed, or reporting
  // an outage that clears by itself.
  it("fall back to the list when Anthropic is down, logging the call at no cost", async () => {
    const user = await newUser();
    const down = fakeAnthropic(new Anthropic.APIConnectionError({ message: "Connection error." }));
    expect(await writeNudges(down.ai, pool, user, [sam], NOW)).toEqual({ result: "failed", nudges: [fromList] });
    expect(await loggedFor(user.id)).toEqual([{ result: "failed", input_tokens: 0, output_tokens: 0, cost: "0" }]);
    expect(down.reported).toEqual([]);
  });

  // Spec 010, "The AI calls" (Tim, 2026-12-20): each call's time from sending it to the whole answer, or to giving up,
  // timed on the server; a capped call is never sent, so it has none. Break: no time saved, one taken before the
  // answer came, or a time made up for a capped call.
  it("log how long each call took, and no time for a capped call", async () => {
    const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));
    const answered = await newUser();
    const slow: Ai = {
      ask: async () => {
        await wait(80);
        return message({ friends: [{ friend: 1, nudges: [coffee] }] });
      },
      report: () => {},
    };
    await writeNudges(slow, pool, answered, [sam], NOW);
    const failed = await newUser();
    const down: Ai = {
      ask: async () => {
        await wait(40);
        throw new Anthropic.APIConnectionError({ message: "down" });
      },
      report: () => {},
    };
    await writeNudges(down, pool, failed, [sam], NOW);
    const capped = await newUser();
    await made(capped.id, 40, "ok", "2031-03-14T13:00:00Z");
    await writeNudges(slow, pool, capped, [sam], NOW);
    // The call each account made now, not the 40 made earlier.
    const timed = async (userId: string) =>
      (
        await pool.query<{ ms: number | null }>("select duration_ms as ms from ai_calls where user_id = $1 and created_at = $2", [
          userId,
          NOW,
        ])
      ).rows.map((r) => r.ms);
    const [okMs, failedMs, cappedMs] = [await timed(answered.id), await timed(failed.id), await timed(capped.id)];
    // A timer can fire a millisecond or two early, so a little under the wait.
    expect([okMs.length, (okMs[0] ?? 0) >= 75, failedMs.length, (failedMs[0] ?? 0) >= 35, cappedMs]).toEqual([1, true, 1, true, [null]]);
  });

  // Break: a bad key in Railway goes unnoticed, every night using the list for everyone.
  it("fall back to the list on a bad key, and report it", async () => {
    const user = await newUser();
    const error = new Anthropic.AuthenticationError(
      401,
      { type: "error", error: { type: "authentication_error", message: "invalid x-api-key" } },
      "invalid x-api-key",
      new Headers(),
    );
    const badKey = fakeAnthropic(error);
    expect(await writeNudges(badKey.ai, pool, user, [sam], NOW)).toEqual({ result: "failed", nudges: [fromList] });
    expect(badKey.reported).toEqual(["Anthropic 401 authentication_error: turned away (AuthenticationError 401) [auth]"]);
  });

  // Break: each friend picking from the list alone, so everyone on a night without AI gets the same nudge.
  it("give friends different nudges from the list on the same night", async () => {
    const user = await newUser();
    const otherSam = { ...sam, shortName: "Sam R." };
    expect(await writeNudges(null, pool, user, [sam, otherSam], NOW)).toEqual({
      result: null,
      nudges: [fromList, nextFromList],
    });
    // Nor the one Claude wrote for another friend.
    const onlyFirst = fakeAnthropic(message({ friends: [{ friend: 1, nudges: [fromList] }] }));
    expect(await writeNudges(onlyFirst.ai, pool, user, [sam, otherSam], NOW)).toEqual({
      result: "ok",
      nudges: [fromList, nextFromList],
    });
  });

  // Break: sending a call over a cap (capReached itself is tested in ai-calls.test.ts).
  it("make no call at a cap, and log it as capped", async () => {
    const user = await newUser();
    await made(user.id, 40, "ok", "2031-03-14T13:00:00Z");
    const anthropic = fakeAnthropic(message({ friends: [{ friend: 1, nudges: [coffee] }] }));
    expect(await writeNudges(anthropic.ai, pool, user, [sam], NOW)).toEqual({ result: "capped", nudges: [fromList] });
    expect(anthropic.sent).toEqual([]);
    expect((await loggedFor(user.id)).filter((row) => row.result === "capped")).toEqual([
      { result: "capped", input_tokens: 0, output_tokens: 0, cost: "0" },
    ]);
  });

  // Break: letting the SDK parse the answer first, so a refusal or a cut-off answer throws and is logged as a free
  // failed call, and reported.
  it("read the answer itself through the real SDK, a refusal included", async () => {
    const user = await newUser();
    const reported: string[] = [];
    const report = (problem: string, reason: string, tags?: Record<string, string>) =>
      reported.push(`${problem}: ${reason} [${tags?.anthropic_reason ?? ""}]`);
    const sdk = (fetch: typeof globalThis.fetch) => anthropicFrom({ ANTHROPIC_API_KEY: "test" }, report, fetch);
    const answer = JSON.stringify({ friends: [{ friend: 1, nudges: [coffee] }] });
    expect(await writeNudges(sdk(streamed(answer, "end_turn")), pool, user, [sam], NOW)).toEqual({
      result: "ok",
      nudges: [coffee],
    });
    const refusal = streamed("I can't help with that.", "refusal");
    expect(await writeNudges(sdk(refusal), pool, user, [sam], NOW)).toEqual({ result: "refused", nudges: [fromList] });
    const cutOff = streamed('{"friends": [', "max_tokens");
    expect(await writeNudges(sdk(cutOff), pool, user, [sam], NOW)).toEqual({ result: "bad_answer", nudges: [fromList] });
    expect((await loggedFor(user.id)).map((row) => `${row.result} ${row.cost}`).sort()).toEqual([
      "bad_answer 0.00035",
      "ok 0.00035",
      "refused 0.00035",
    ]);
    expect(reported).toEqual([]);
  });

  // Break: retrying a spend limit, which keeps failing until it's raised, or not reporting it or used-up credit, so
  // every AI call fails and nobody hears. Anthropic's caps (monthly, or a contract's) answer 429 with their code; a
  // limit we set in the Console and used-up credit answer 400.
  it("give up at once when out of credit or at a spend limit, and report it", async () => {
    const user = await newUser();
    const reported: string[] = [];
    const report = (problem: string, reason: string, tags?: Record<string, string>) =>
      reported.push(`${problem}: ${reason} [${tags?.anthropic_reason ?? ""}]`);
    let sent = 0;
    const refusing = (status: number, error: object): typeof globalThis.fetch => () => {
      sent += 1;
      const body = JSON.stringify({ type: "error", error, request_id: "req_test" });
      return Promise.resolve(new Response(body, { status, headers: { "content-type": "application/json" } }));
    };
    const cap = refusing(429, {
      type: "rate_limit_error",
      message: "You have reached your API usage limits: your organization has crossed its monthly API usage threshold",
      details: { error_code: "enforced_spend_limit_reached" },
    });
    const contract = refusing(429, {
      type: "rate_limit_error",
      message: "You have reached your contract's API usage limits",
      details: { error_code: "contract_spend_limit_reached" },
    });
    const ours = refusing(400, {
      type: "invalid_request_error",
      message: "You have reached your specified API usage limits. You will regain access on 2032-01-01 at 00:00 (UTC).",
    });
    const credit = refusing(400, {
      type: "invalid_request_error",
      message: "Your credit balance is too low to access the Anthropic API. Please go to Plans & Billing to upgrade or purchase credits.",
    });
    for (const fetch of [cap, contract, ours, credit]) {
      const ai = anthropicFrom({ ANTHROPIC_API_KEY: "test" }, report, fetch);
      expect(await writeNudges(ai, pool, user, [sam], NOW)).toEqual({ result: "failed", nudges: [fromList] });
    }
    expect([sent, reported]).toEqual([
      4,
      [
        "Anthropic 429 rate_limit_error: out of credit or at a spend limit (EnforcedSpendLimitReachedError 429) [other]",
        "Anthropic 429 rate_limit_error: out of credit or at a spend limit (ContractSpendLimitReachedError 429) [other]",
        "Anthropic 400 invalid_request_error: out of credit or at a spend limit (BadRequestError 400) [spend_limit]",
        "Anthropic 400 invalid_request_error: out of credit or at a spend limit (BadRequestError 400) [credit_low]",
      ],
    ]);
  });

  // Spec 010, "The AI calls" (Tim 2026-12-20): a call Anthropic couldn't answer (overloaded) is tried again as often as
  // its wait allows, and only while its time lasts. Break: the client's 2 retries used where the chat allows 1, or a
  // retry left running past the wait.
  it("try a call again only as often as its wait allows, and only within its time", async () => {
    const overloadedFirst = (times: number, retryAfterMs: number) => {
      let sent = 0;
      const answer = streamed("{}", "end_turn");
      const fetch: typeof globalThis.fetch = (input, init) => {
        sent += 1;
        if (sent > times) return answer(input, init);
        const body = JSON.stringify({ type: "error", error: { type: "overloaded_error", message: "Overloaded" } });
        const headers = { "content-type": "application/json", "retry-after-ms": String(retryAfterMs) };
        return Promise.resolve(new Response(body, { status: 529, headers }));
      };
      return { ai: anthropicFrom({ ANTHROPIC_API_KEY: "test" }, () => undefined, fetch), sent: () => sent };
    };
    const request: MessageCreateParamsNonStreaming = { model: "claude-haiku-5-5", max_tokens: 10, messages: [{ role: "user", content: "hi" }] };
    const outcome = async (times: number, retryAfterMs: number, within: number) => {
      const { ai, sent } = overloadedFirst(times, retryAfterMs);
      const started = performance.now();
      const answered = await ai?.ask(request, { within, retries: 1 }).then(() => "answered", () => "failed");
      return [answered, sent(), performance.now() - started < within + 150];
    };
    expect(await outcome(1, 10, 5_000)).toEqual(["answered", 2, true]);
    expect(await outcome(2, 10, 5_000)).toEqual(["failed", 2, true]);
    // The retry would start after 500 ms, past the 200 ms the call has.
    expect(await outcome(1, 500, 200)).toEqual(["failed", 1, true]);
  });

  // Break: requiring the key (the server or a test crashes on the Mac), or logging a call that was never made.
  it("use the list without a key, logging nothing", async () => {
    const user = await newUser();
    expect(anthropicFrom({ ANTHROPIC_API_KEY: "" }, () => {})).toBeNull();
    expect(await writeNudges(anthropicFrom({}, () => {}), pool, user, [sam], NOW)).toEqual({ result: null, nudges: [fromList] });
    expect(await loggedFor(user.id)).toEqual([]);
  });
});
