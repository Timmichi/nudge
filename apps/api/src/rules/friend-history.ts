// The "With Leo" list on a friend's page (specs/003-friends "Friend history"): everything that happened with one friend,
// newest first. It says what the flame's rules say (late.ts), so the list and the flame never disagree. Pure: plain
// values in, no database and no clock. Days are Nudge days (YYYY-MM-DD).
import { asKept, type Miss, type PromiseDay } from "./late.js";
import type { MemberState } from "./promises.js";
import { onTheirPage } from "./sentences.js";
import type { CountsAs } from "./stars.js";

// did: a nudge or a catch-up you did ("Called"). kept, kept_late: a promise kept by its day, or after it. late: a due day
// that passed. missed: a promise whose day passed with no answer. let_go, they_cancelled, called_off: the other promises.
export type HistoryKind = "did" | "kept" | "kept_late" | "late" | "missed" | "let_go" | "they_cancelled" | "called_off";

export interface HistoryItem {
  id: string;
  kind: HistoryKind;
  // The day you did it; for the rest the promise's day, or the due day.
  day: string;
  // A promise's words, to follow others: "lunch", "call Leo".
  title?: string;
  countsAs?: CountsAs;
  // What it added with this friend, the Kept your word bonus included. Left out when it added none.
  stars?: number;
  // When it was saved (ms), for the order inside one day.
  at: number;
}

// Your row for this friend on a bubble that isn't deleted.
export interface HistoryRow {
  id: string;
  kind: "nudge" | "promise" | "caught_up";
  text: string;
  countsAs: CountsAs;
  day: string | null;
  state: MemberState;
  doneOn: string | null;
  stars: number;
  at: number;
}

export interface WithFriend {
  shortName: string;
  rows: HistoryRow[];
  promises: PromiseDay[];
  misses: Miss[];
}

type What = Pick<HistoryItem, "kind" | "day">;

// What a row says, or null for one the list leaves out: still to come, or a nudge you skipped or let pass.
function whatHappened(row: HistoryRow, promises: PromiseDay[], today: string): What | null {
  // "I went anyway", after they cancelled, is something you did.
  if (row.state === "friend_cancelled" && row.doneOn !== null) return { kind: "did", day: row.doneOn };
  if (row.kind !== "promise") return row.state === "done" && row.doneOn !== null ? { kind: "did", day: row.doneOn } : null;
  if (row.day === null) return null;
  if (row.state === "friend_cancelled") return { kind: "they_cancelled", day: row.day };
  if (row.state === "cancelled") return { kind: "called_off", day: row.day };
  const found = promises.find((p) => p.bubbleId === row.id);
  if (found === undefined) return null;
  const promise = asKept(found);
  switch (promise.state) {
    case "kept":
      return { kind: promise.on > promise.day ? "kept_late" : "kept", day: promise.on };
    case "let_go":
      return { kind: "let_go", day: promise.day };
    case "open":
      return promise.day < today ? { kind: "missed", day: promise.day } : null;
  }
}

// Newest first. `names`: every friend you have, for the promises' words.
export function friendHistory({ shortName, rows, promises, misses }: WithFriend, names: string[], today: string): HistoryItem[] {
  const happened = rows.flatMap((row): HistoryItem[] => {
    const what = whatHappened(row, promises, today);
    if (what === null) return [];
    return [
      {
        id: row.id,
        ...what,
        ...(what.kind === "did" ? {} : { title: onTheirPage(row.text, shortName, row.countsAs, names) }),
        countsAs: row.countsAs,
        ...(row.stars > 0 ? { stars: row.stars } : {}),
        at: row.at,
      },
    ];
  });
  // A missed promise on the due day is one missed day, and its own row says it. Kept late, that row is on another day.
  const told = new Set(happened.filter((h) => h.kind === "missed" || h.kind === "let_go").map((h) => h.day));
  const wasDue = (m: Miss) => m.reason === "due_day" || m.dueDayEndedOn !== undefined;
  const late = misses.filter((m) => wasDue(m) && !told.has(m.day)).map(({ day }): HistoryItem => ({ id: `due-${day}`, kind: "late", day, at: 0 }));
  return [...happened, ...late].sort(newestFirst);
}

type Place = Pick<HistoryItem, "day" | "at" | "id">;
const newestFirst = (a: Place, b: Place): number => b.day.localeCompare(a.day) || b.at - a.at || b.id.localeCompare(a.id);

export const HISTORY_PAGE = 30;
// Where a page ended: its last item's place in the order. So the next page goes on from there even when that item was
// undone in between.
export const PAGE_END = /^\d{4}-\d{2}-\d{2}\.\d{1,15}\.[0-9a-z-]{1,40}$/;

export interface HistoryPage {
  items: HistoryItem[];
  // Ask again with it for older ones; null when there are none.
  next: string | null;
}

// `after`: the `next` of the page before (PAGE_END), or null for the newest.
export function historyPage(items: HistoryItem[], after: string | null): HistoryPage {
  const [day = "", at = "", id = ""] = after?.split(".") ?? [];
  const older = after === null ? items : items.filter((item) => newestFirst(item, { day, at: Number(at), id }) > 0);
  const page = older.slice(0, HISTORY_PAGE);
  const last = page.at(-1);
  return {
    items: page,
    next: last === undefined || older.length <= HISTORY_PAGE ? null : `${last.day}.${String(last.at)}.${last.id}`,
  };
}
