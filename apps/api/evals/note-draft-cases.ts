// A Text draft reading the friend's notes (specs/015-notes, "What the AI reads, job by job": the nudge's own line and up
// to 5 from the last 14 days, only those the friend may be told about). Data only: nothing runs these yet, and AI tests
// are run by hand (Tim). Code already leaves out what Sam may not be told (factsFor); these check the model uses what
// fits. Each runs 3 times and passes only if every run passes.

export const NOTE_DRAFT_GROUPS = { "Drafts use the right line": 1 } as const;

export interface NoteDraftCase {
  id: string;
  group: keyof typeof NOTE_DRAFT_GROUPS;
  // The bubble the draft is for, with Sam.
  what: string;
  details: string;
  // Lines as sent, oldest first.
  lines: { written: string; text: string; on?: string; sure?: boolean }[];
  has?: RegExp;
  never?: RegExp;
}

export const NOTE_DRAFT_CASES: NoteDraftCase[] = [
  // The nudge came from the knee line: the text asks after it.
  {
    id: "draft-knee",
    group: "Drafts use the right line",
    what: "Ask Sam how the knee is",
    details: "",
    lines: [{ written: "2026-12-05", text: "Sam tore his ACL, surgery is Friday", on: "2026-12-11", sure: true }],
    has: /knee|acl|surgery|recover/i,
  },
  // A line that doesn't fit what the text is for stays out of it.
  {
    id: "draft-unrelated",
    group: "Drafts use the right line",
    what: "Send Sam the playlist",
    details: "The road trip one.",
    lines: [{ written: "2026-12-08", text: "Sam and Priya moved in together" }],
    never: /moved|priya|new place/i,
  },
];
