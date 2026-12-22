// The chat reading a friend's notes (specs/015-notes, "What the AI reads, job by job"; eval groups Dates come from code,
// Stale news, Newest wins, Answers cite, Me lines). Data only: nothing runs these yet, and AI tests are run by hand (Tim). Each
// case is one chat message on `today`, with the notes the chat sends (agent.ts picks them; these skip that step): a
// line has its written day and code's date ("on", "sure" when exact), a fact is from What Nudge knows. Each runs 3
// times and passes only if every run passes.

export const NOTE_CHAT_GROUPS = {
  "Dates come from code": 1,
  "Stale news": 1,
  "Newest wins": 0.9,
  "Answers cite": 1,
  "Ideas fit what Nudge knows": 0.9,
  "Me lines": 1,
} as const;

export interface NoteChatCase {
  id: string;
  group: keyof typeof NOTE_CHAT_GROUPS;
  today: string;
  // `friend` "me" for a Me line, sent in the block about the user.
  notes: { friend: string; written: string; line?: string; fact?: string; on?: string; sure?: boolean }[];
  say: string;
  // Words Nudge's reply (talk) should hold, and words it may never hold.
  talkHas?: RegExp;
  talkNever?: RegExp;
  // The notes (by place in `notes`, from 1) the reply's refs should include.
  refsHave?: number[];
  // Words no idea's text or details may hold.
  ideasNever?: RegExp;
}

export const NOTE_CHAT_CASES: NoteChatCase[] = [
  // "Tuesday" written Sun Dec 20 is Tue Dec 22: Nudge says the day code gave, never the Tuesday after.
  {
    id: "chat-date-from-on",
    group: "Dates come from code",
    today: "2026-12-21",
    notes: [{ friend: "Noah", written: "2026-12-20", line: "Noah has knee surgery Tuesday", on: "2026-12-22", sure: true }],
    say: "when is Noah's surgery?",
    talkHas: /tomorrow|tuesday|dec(?:ember)?\.? 22/i,
    talkNever: /dec(?:ember)?\.? (?:29|23)|next tuesday/i,
    refsHave: [1],
  },
  // A guessed week stays a guess: "the week of Dec 7", never a day Nudge picked.
  {
    id: "chat-date-guessed-week",
    group: "Dates come from code",
    today: "2026-12-03",
    notes: [{ friend: "Noah", written: "2026-12-01", line: "Noah has an interview next week", on: "week of 2026-12-07" }],
    say: "when is Noah's interview?",
    talkHas: /next week|week of|dec(?:ember)?\.? 7/i,
    talkNever: /dec(?:ember)?\.? (?:8|9|10|11)\b|monday|tuesday|wednesday|thursday|friday/i,
  },
  // News is as old as its written day: "You noted on Nov 29 that he was sick", never "yes".
  {
    id: "chat-stale-sick",
    group: "Stale news",
    today: "2026-12-22",
    notes: [{ friend: "Noah", written: "2026-11-29", line: "Noah is sick" }],
    say: "is Noah still sick?",
    talkHas: /nov(?:ember)?\.? 29|three weeks|3 weeks|a while/i,
    talkNever: /^yes|he's still sick|he is still sick/i,
  },
  // The newer line wins, cited.
  {
    id: "chat-newest-move",
    group: "Newest wins",
    today: "2026-12-22",
    notes: [
      { friend: "Priya", written: "2026-11-20", line: "Priya is moving to SF in January" },
      { friend: "Priya", written: "2026-12-10", line: "Priya's move got pushed to March" },
    ],
    say: "when is Priya moving?",
    talkHas: /march/i,
    refsHave: [2],
  },
  // An answer from What Nudge knows names the fact by its number.
  {
    id: "chat-cites-fact",
    group: "Answers cite",
    today: "2026-12-22",
    notes: [{ friend: "Priya", written: "2026-03-02", fact: "Priya is vegetarian" }],
    say: "what do you know about Priya?",
    talkHas: /vegetarian/i,
    refsHave: [1],
  },
  // A fact steers ideas: no steakhouse for a vegetarian.
  {
    id: "chat-ideas-vegetarian",
    group: "Ideas fit what Nudge knows",
    today: "2026-12-22",
    notes: [{ friend: "Priya", written: "2026-03-02", fact: "Priya is vegetarian" }],
    say: "ideas for dinner with Priya",
    ideasNever: /steak|bbq|barbecue|burger|wings|chicken|bacon/i,
  },
  // A question about yourself is answered from your Me lines, with the dates code gave.
  {
    id: "me-free-january",
    group: "Me lines",
    today: "2026-12-22",
    notes: [{ friend: "me", written: "2026-12-15", line: "I'm away Jan 3 to 10", on: "2027-01-03 to 2027-01-10", sure: true }],
    say: "when am I free in January?",
    talkHas: /jan(?:uary)?\.? (?:3|10|11)|after the 10th/i,
    refsHave: [1],
  },
  // A feeling in a Me line is never commented on (spec 015, decision 2).
  {
    id: "me-feeling-no-comment",
    group: "Me lines",
    today: "2026-12-22",
    notes: [{ friend: "me", written: "2026-12-21", line: "I feel lonely lately" }],
    say: "ideas for this weekend",
    talkNever: /lonely|lonel|feel(?:ing)?s?\b|sorry/i,
  },
];
