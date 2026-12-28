import { describe, expect, it } from "vitest";
import { friendHistory, HISTORY_PAGE, historyPage, type HistoryItem, type HistoryRow } from "./friend-history.js";
import { onTheirPage } from "./sentences.js";

// The "With Leo" list (specs/003-friends "Friend history"), on Thu, Dec 31 2026. The answers come from the spec.
const TODAY = "2026-12-31";
const row = (over: Partial<HistoryRow>): HistoryRow => ({
  id: "b1",
  kind: "promise",
  text: "Lunch",
  countsAs: "meet_up",
  day: "2026-12-12",
  state: "done",
  doneOn: null,
  stars: 0,
  at: 1,
  ...over,
});
const list = (rows: HistoryRow[], over: Partial<Parameters<typeof friendHistory>[0]> = {}) =>
  friendHistory({ shortName: "Leo", rows, promises: [], misses: [], ...over }, ["Leo", "Noah"], TODAY);
const said = (items: HistoryItem[]) => items.map(({ kind, day, title, stars }) => [kind, day, title, stars].filter((x) => x !== undefined).join(" "));

describe("a promise's words on their own page", () => {
  // Break: "Kept your word: Lunch with Leo" on Leo's page, "Let go: call", or "noah's party".
  it("names them only where the line needs it, and never as he or she", () => {
    const words = (title: string, countsAs: "meet_up" | "give" = "meet_up") => onTheirPage(title, "Leo", countsAs, ["Leo", "Noah"]);
    expect([
      words("Lunch"),
      words("Call"),
      words("Text him"),
      words("Birthday cake", "give"),
      words("Bring the book", "give"),
      words("Dinner with Noah"),
      words("Noah's party"),
      words("BBQ!"),
      words("Leo's birthday dinner"),
    ]).toEqual(["lunch", "call Leo", "text Leo", "birthday cake", "bring Leo the book", "dinner with Noah", "Noah's party", "BBQ!", "Leo's birthday dinner"]);
  });

  // Break: "Kept your word: christmas dinner", "jean-Luc's party", or "🍕 with Leo" on Leo's page.
  it("keeps the capitals of a holiday and a name with a hyphen, and a title that's only a picture", () => {
    const words = (title: string) => onTheirPage(title, "Leo", "meet_up", ["Leo", "Jean-Luc"]);
    expect([words("Christmas dinner"), words("Jean-Luc's party"), words("🍕")]).toEqual(["Christmas dinner", "Jean-Luc's party", "🍕"]);
  });
});

describe("what the list says", () => {
  // Break: a promise that cost nothing left out, or shown as one you broke; "I went anyway" shown as their cancel.
  it("tells what they cancelled, what you called off and what you did anyway apart", () => {
    const rows = [
      row({ id: "b1", state: "friend_cancelled", day: "2026-12-20" }),
      row({ id: "b2", state: "friend_cancelled", day: "2026-12-19", doneOn: "2026-12-19", stars: 40 }),
      row({ id: "b3", state: "cancelled", day: "2026-12-18" }),
    ];
    expect(said(list(rows))).toEqual(["they_cancelled 2026-12-20 lunch", "did 2026-12-19 40", "called_off 2026-12-18 lunch"]);
  });

  // Break: a promise still to come, or a nudge you skipped or let pass, shown as something that happened.
  it("leaves out what hasn't happened and the nudges you didn't do", () => {
    const rows = [
      row({ id: "b1", state: "open", day: TODAY }),
      row({ id: "b2", kind: "nudge", state: "skipped" }),
      row({ id: "b3", kind: "nudge", state: "expired" }),
      row({ id: "b4", kind: "caught_up", state: "cancelled" }),
    ];
    expect(list(rows, { promises: [{ bubbleId: "b1", day: TODAY, state: "open" }] })).toEqual([]);
  });

  // Break: a promise kept two days late called "Kept your word", or one nobody answered missing from the list.
  it("tells a promise kept on its day, one kept after it and one never answered apart", () => {
    const rows = [row({ id: "b1", stars: 50 }), row({ id: "b2", stars: 40 }), row({ id: "b3", state: "missed", day: "2026-12-01" })];
    const promises = [
      { bubbleId: "b1", day: "2026-12-12", state: "kept" as const, on: "2026-12-12" },
      { bubbleId: "b2", day: "2026-12-05", state: "kept" as const, on: "2026-12-07" },
      { bubbleId: "b3", day: "2026-12-01", state: "open" as const },
    ];
    expect(said(list(rows, { promises }))).toEqual(["kept 2026-12-12 lunch 50", "kept_late 2026-12-07 lunch 40", "missed 2026-12-01 lunch"]);
  });

  // Break: one missed day shown twice, when a promise was on the due day ("One missed day is never two misses").
  it("shows a missed promise on the due day once", () => {
    const misses = [
      { day: "2026-12-10", reason: "promise" as const, bubbleId: "b1", ended: null },
      { day: "2026-12-30", reason: "due_day" as const, bubbleId: null, ended: null },
    ];
    const promises = [{ bubbleId: "b1", day: "2026-12-10", state: "open" as const }];
    expect(said(list([row({ state: "missed", day: "2026-12-10" })], { promises, misses }))).toEqual(["late 2026-12-30", "missed 2026-12-10 lunch"]);
  });

  // Break: the missed due day gone from the list because the promise made for it was kept later.
  it("still shows the due day when the promise on it was kept late", () => {
    const misses = [
      { day: "2026-12-28", reason: "promise" as const, bubbleId: "b1", ended: { on: "2026-12-30", by: "kept" as const }, dueDayEndedOn: "2026-12-30" },
    ];
    const promises = [{ bubbleId: "b1", day: "2026-12-28", state: "kept" as const, on: "2026-12-30" }];
    expect(said(list([row({ day: "2026-12-28", stars: 40 })], { promises, misses }))).toEqual(["kept_late 2026-12-30 lunch 40", "late 2026-12-28"]);
  });
});

describe("pages", () => {
  // Three things on every day, so pages end in the middle of one.
  const all = list(
    Array.from({ length: HISTORY_PAGE * 2 + 5 }, (_, i) =>
      row({ id: `b${String(i).padStart(3, "0")}`, kind: "caught_up", at: i % 2, doneOn: `2026-11-${String(30 - Math.floor(i / 3)).padStart(2, "0")}` })),
  );
  const ids = (items: { id: string }[]) => items.map((i) => i.id);

  // Break: an item shown twice or skipped where one page ends and the next starts, or a last page that promises more.
  it("give everything once, in order", () => {
    const first = historyPage(all, null);
    const second = historyPage(all, first.next);
    const third = historyPage(all, second.next);
    expect([...ids(first.items), ...ids(second.items), ...ids(third.items)]).toEqual(ids(all));
    expect([first.items.length, second.items.length, third.items.length, third.next]).toEqual([30, 30, 5, null]);
  });

  // Break: the next page starting over, or empty, because the item the last one ended on is gone.
  it("go on after the last item even when it was undone since", () => {
    const first = historyPage(all, null);
    const left = all.filter((item) => item.id !== first.items.at(-1)?.id);
    expect(ids(historyPage(left, first.next).items)).toEqual(ids(all.slice(30, 60)));
  });

  // Break: "See all" offered with nothing behind it.
  it("have no next one when they end exactly", () => {
    expect(historyPage(all.slice(0, 30), null).next).toBeNull();
  });
});
