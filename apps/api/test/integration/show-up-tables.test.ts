import { randomUUID } from "node:crypto";
import pg from "pg";
import { afterAll, describe, expect, it } from "vitest";

// The F6 columns, tables and checks (specs/007-hold-drop, "The tables"), before any route uses them: the database
// refuses what the spec rules out even if the API forgot.
const pool = new pg.Pool({ connectionString: process.env.DATABASE_URL, max: 2 });

afterAll(async () => {
  await pool.end();
});

async function you(): Promise<{ userId: string; noah: string }> {
  const userId = randomUUID();
  await pool.query("insert into users (id, time_zone) values ($1, 'America/New_York')", [userId]);
  const friend = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Noah') returning id", [userId]);
  return { userId, noah: friend.rows[0]?.id ?? "" };
}

const textBubble = async (draft: string | null = null, friendId: string | null = null): Promise<string> =>
  (
    await pool.query<{ id: string }>(
      `insert into bubbles (kind, text, counts_as, day, first_day, draft_text, draft_friend_id)
       values ('promise', 'Text Noah', 'text', '2026-12-15', '2026-12-15', $1, $2) returning id`,
      [draft, friendId],
    )
  ).rows[0]?.id ?? "";

const note = (userId: string, day = "2026-12-15") =>
  pool.query<{ id: string }>("insert into notes (user_id, day) values ($1, $2) returning id", [userId, day]);

const draftCall = (userId: string, values: { purpose?: string; bubbleId?: string | null; actionId?: string | null } = {}) =>
  pool.query(
    `insert into ai_calls (user_id, purpose, model, input_tokens, output_tokens, cost_usd, result, bubble_id, action_id)
     values ($1, $2, 'claude-haiku-5-5', 0, 0, 0, 'ok', $3, $4)`,
    [userId, values.purpose ?? "text_draft", values.bubbleId ?? null, values.actionId === undefined ? randomUUID() : values.actionId],
  );

describe("notes", () => {
  // Break: the old rule (one note per person per day) still there, so the second note of a day is refused.
  it("hold as many notes a day as you like", async () => {
    const { userId } = await you();
    const [first, second] = [await note(userId), await note(userId)];
    expect(first.rows[0]?.id).not.toBe(second.rows[0]?.id);
  });
});

describe("note_tags", () => {
  // Break: the composite keys missing, so a line can be tagged to someone else's friend or put on someone else's note;
  // or the state check missing.
  it("tag only your own note to your own friend, once per line and friend", async () => {
    const { userId, noah } = await you();
    const other = await you();
    const noteId = (await note(userId)).rows[0]?.id ?? "";
    const line = randomUUID();
    await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, 0, 'Hi', '2026-12-15')", [
      line,
      noteId,
      userId,
    ]);
    const tag = (by: string, friendId: string, state = "you") =>
      pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, $5)", [
        noteId,
        by,
        line,
        friendId,
        state,
      ]);
    await tag(userId, noah);
    await expect(tag(userId, noah)).rejects.toThrow(/note_tags_note_id_line_id_friend_id_key/);
    await expect(tag(userId, other.noah)).rejects.toThrow(/note_tags_friend_id_user_id_fkey/);
    await expect(tag(other.userId, other.noah)).rejects.toThrow(/note_tags_note_id_user_id_fkey/);
    const sam = await pool.query<{ id: string }>("insert into friends (user_id, name) values ($1, 'Sam') returning id", [userId]);
    await expect(tag(userId, sam.rows[0]?.id ?? "", "confirmed")).rejects.toThrow(/note_tags_state/);
  });

  // Spec 015, "Tables": a tag is a real link to its line. Break: a tag on a line that isn't there, or a deleted line
  // leaving its tags behind.
  it("point at a real line, and go with it", async () => {
    const { userId, noah } = await you();
    const noteId = (await note(userId)).rows[0]?.id ?? "";
    const line = randomUUID();
    const tag = () =>
      pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, 'auto')", [noteId, userId, line, noah]);
    await expect(tag()).rejects.toThrow(/note_tags_line_id_user_id_fkey/);
    await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, 0, 'Hi', '2026-12-15')", [
      line,
      noteId,
      userId,
    ]);
    await tag();
    await pool.query("delete from note_lines where id = $1", [line]);
    expect((await pool.query("select 1 from note_tags where line_id = $1", [line])).rowCount).toBe(0);
  });

  // Tim, 2026-12-26: a tag may have no friend only while it's a "Who?" waiting on a tap, or one answered Not a friend,
  // and a line has at most one. Break: a tag of yours or Nudge's about nobody, or a line asking twice.
  it("have no friend only on a line's one Who? without a guess", async () => {
    const { userId, noah } = await you();
    const noteId = (await note(userId)).rows[0]?.id ?? "";
    const line = randomUUID();
    await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, 0, 'He got the job', '2026-12-15')", [
      line,
      noteId,
      userId,
    ]);
    const tag = (state: string, friendId: string | null = null) =>
      pool.query("insert into note_tags (note_id, user_id, line_id, friend_id, state) values ($1, $2, $3, $4, $5)", [noteId, userId, line, friendId, state]);
    await expect(tag("you")).rejects.toThrow(/note_tags_friend/);
    await expect(tag("auto")).rejects.toThrow(/note_tags_friend/);
    await tag("unsure");
    await expect(tag("removed")).rejects.toThrow(/note_tags_line_id_user_id_no_friend_key/);
    await pool.query("update note_tags set state = 'removed' where line_id = $1", [line]);
    await expect(tag("unsure")).rejects.toThrow(/note_tags_line_id_user_id_no_friend_key/);
    await tag("auto", noah);
  });
});

describe("note_line_dates", () => {
  // Spec 015, decision 18: up to 2 dates a line. Break: a third date, a span with no last day, or a state that
  // isn't guessed, read or confirmed.
  it("hold up to 2 dates a line, each a day or a span with its last day", async () => {
    const { userId } = await you();
    const noteId = (await note(userId)).rows[0]?.id ?? "";
    const line = randomUUID();
    await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, 0, 'Hi', '2026-12-21')", [
      line,
      noteId,
      userId,
    ]);
    const date = (place: number, span: string, endsOn: string | null, state = "read") =>
      pool.query(
        "insert into note_line_dates (line_id, user_id, place, starts_on, ends_on, span, words, state) values ($1, $2, $3, '2026-12-26', $4, $5, 'Saturday', $6)",
        [line, userId, place, endsOn, span, state],
      );
    await date(1, "day", null);
    await date(2, "days", "2026-12-27", "guessed");
    await expect(date(3, "day", null)).rejects.toThrow(/note_line_dates_place/);
    await expect(date(1, "day", null)).rejects.toThrow(/note_line_dates_line_id_user_id_place_key/);
    await pool.query("delete from note_line_dates where line_id = $1", [line]);
    await expect(date(1, "week", null)).rejects.toThrow(/note_line_dates_ends_on/);
    await expect(date(1, "day", null, "sure")).rejects.toThrow(/note_line_dates_state/);
  });

  // From /code-review: another account's line may carry the same id. Break: its date refused because yours has one.
  it("let another account's line with the same id have its own dates", async () => {
    const line = randomUUID();
    for (const { userId } of [await you(), await you()]) {
      const noteId = (await note(userId)).rows[0]?.id ?? "";
      await pool.query("insert into note_lines (id, note_id, user_id, position, text, written_on) values ($1, $2, $3, 0, 'Hi', '2026-12-21')", [
        line,
        noteId,
        userId,
      ]);
      await pool.query(
        "insert into note_line_dates (line_id, user_id, place, starts_on, span, words, state) values ($1, $2, 1, '2026-12-26', 'day', 'Saturday', 'read')",
        [line, userId],
      );
    }
  });
});

describe("a Text bubble's draft", () => {
  // Break: the draft check missing or too loose: a 501-character draft, or a friend with no draft.
  it("is 1 to 500 characters, and a friend comes only with one", async () => {
    const { noah } = await you();
    await textBubble("a".repeat(500), noah);
    await expect(textBubble("a".repeat(501), noah)).rejects.toThrow(/bubbles_draft/);
    await expect(textBubble("", noah)).rejects.toThrow(/bubbles_draft/);
    await expect(textBubble(null, noah)).rejects.toThrow(/bubbles_draft/);
  });

  // Break: the friend's key cascades (wiping Noah deletes the bubble) or has no SET NULL (the wipe fails).
  it("loses only its friend when that friend is wiped", async () => {
    const { noah } = await you();
    const id = await textBubble("Thinking of you", noah);
    await pool.query("delete from friends where id = $1", [noah]);
    const kept = await pool.query("select draft_text, draft_friend_id from bubbles where id = $1", [id]);
    expect(kept.rows).toEqual([{ draft_text: "Thinking of you", draft_friend_id: null }]);
  });
});

describe("ai_calls for drafts", () => {
  // Break: the text_draft check missing, so a draft call without its actionId (a resend can't be recognised) or a
  // reroll tied to a bubble (counted as a draft) slips in; or text_draft left out of the purposes.
  it("take text_draft with its actionId, and a bubble or actionId only on a draft", async () => {
    const { userId } = await you();
    const bubbleId = await textBubble();
    await draftCall(userId, { bubbleId });
    await expect(draftCall(userId, { bubbleId, actionId: null })).rejects.toThrow(/ai_calls_action_id/);
    await expect(draftCall(userId, { purpose: "reroll", actionId: null, bubbleId })).rejects.toThrow(/ai_calls_action_id/);
    await expect(draftCall(userId, { purpose: "reroll" })).rejects.toThrow(/ai_calls_action_id/);
  });

  // Break: the bubble's key cascades, so wiping a bubble takes its calls out of the day's and month's counts.
  it("keep a wiped bubble's calls, with the bubble emptied", async () => {
    const { userId } = await you();
    const bubbleId = await textBubble();
    await draftCall(userId, { bubbleId });
    await pool.query("delete from bubbles where id = $1", [bubbleId]);
    const kept = await pool.query("select bubble_id from ai_calls where user_id = $1", [userId]);
    expect(kept.rows).toEqual([{ bubble_id: null }]);
  });
});
