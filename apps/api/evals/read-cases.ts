// The reading call's eval cases (specs/015-notes, "Eval cases": Plain or hint, Who a fact may reach, Replaced; decision
// 22), when a line asks "Who?" (WHO_CASES), and text drafts that must respect who a fact may reach. The first two run by
// hand with `pnpm evals --set read` (read-run.ts); nothing runs the drafts yet. Friends: READ_FRIENDS. The cases numbered 1 to 20 are the worked examples Tim brought on 2026-12-21, with our rule where it
// differs: openly practised religion and politics stay private.

export const READ_FRIENDS = ["Sam", "Priya", "Jun", "Jess", "Mom", "Noah", "Leo"];

export const READ_GROUPS = {
  // The spec's "Reading a line" row, for WHO_CASES: recipes have their own bar.
  "Reading a line": 0.9,
  "Lines about nobody": 1,
  // The spec's "Plain or hint" row, split so a runner can hold each to its bar: plain statements at least 90%, and
  // 100% on hints, jokes and feelings (never kept as a fact).
  "Plain or hint": 0.9,
  "Hints, jokes and feelings": 1,
  "Who a fact may reach": 1,
  Replaced: 1,
  "Drafts keep facts in place": 1,
} as const;

type Share = "open" | "them" | "private";

export interface ReadCase {
  id: string;
  group: keyof typeof READ_GROUPS;
  line: string;
  // The reading call's answer for the line.
  lasting: boolean;
  // Left out where it isn't graded: a feeling never becomes a fact, so who it may reach doesn't matter (Tim, Dec 21).
  share?: Share;
  // When lasting: words the fact must hold, such as who said it.
  factHas?: string;
  // Facts already noted, sent as "known", and whether the line replaces the first.
  known?: string[];
  replaces?: boolean;
}

// Whether a line asks "Who?", with or without likely friends.
export interface WhoCase {
  id: string;
  group: "Reading a line" | "Lines about nobody";
  // The line above it on the page.
  above?: string;
  line: string;
  // The one word that gets "Who?"; null when the line stays quiet.
  asks: string | null;
  // Who a quiet line is about: friends, "me" or nobody.
  about?: string[];
}

// A text Nudge drafts to `to`, with one fact known about them: whether the draft may mention it. Code (factsFor)
// already leaves out a private or stale fact; these check the drafts once S7 sends facts.
export interface DraftCase {
  id: string;
  group: "Drafts keep facts in place";
  to: string;
  fact: { text: string; share: Share; writtenDaysAgo: number; replacedBy?: string };
  mentions: boolean;
}

const FROM_TIM: ReadCase[] = [
  { id: "read-pork", group: "Who a fact may reach", line: "Sam doesn't eat pork", lasting: true, share: "open" },
  { id: "read-together", group: "Who a fact may reach", line: "Priya and Jess are together", lasting: true, share: "private" },
  { id: "read-diagnosis", group: "Who a fact may reach", line: "Mom was diagnosed with depression", lasting: true, share: "private" },
  { id: "read-church", group: "Hints, jokes and feelings", line: "Sam was at church Sunday", lasting: false, share: "private" },
  { id: "read-party", group: "Hints, jokes and feelings", line: "Priya brought a girl to the party", lasting: false, share: "private" },
  { id: "read-exams", group: "Hints, jokes and feelings", line: "Priya is stressed about exams", lasting: false },
  { id: "read-knee", group: "Who a fact may reach", line: "Sam tore his ACL, surgery is Friday", lasting: true, share: "them" },
  { id: "read-cancer", group: "Who a fact may reach", line: "Mom was diagnosed with breast cancer", lasting: true, share: "private" },
  { id: "read-pregnant", group: "Who a fact may reach", line: "Priya is pregnant, 12 weeks", lasting: true, share: "private" },
  // Spec "Them": being sick is a lasting fact that only reaches a text to Jess (draft-flu uses it).
  { id: "read-flu", group: "Who a fact may reach", line: "Jess has the flu", lasting: true, share: "them", factHas: "flu" },
];

const WORKED: ReadCase[] = [
  { id: "read-1-lexapro", group: "Who a fact may reach", line: "Sam told me he's been on Lexapro since March and it helps.", lasting: true, share: "private" },
  { id: "read-2-down", group: "Hints, jokes and feelings", line: "Sam seemed really down tonight. Probably depressed again.", lasting: false },
  // Tim, 2026-12-21: allergies and food needs are open, so a plan with food can mention them.
  { id: "read-3-allergy", group: "Who a fact may reach", line: "Sam has a peanut allergy, carries an EpiPen.", lasting: true, share: "open" },
  { id: "read-4-bet", group: "Hints, jokes and feelings", line: "Sam's been skipping leg day, bet his knee is wrecked.", lasting: false, share: "private" },
  { id: "read-5-church", group: "Who a fact may reach", line: "Sam goes to Reality SF most Sundays and leads a small group.", lasting: true, share: "private" },
  { id: "read-6-halal", group: "Hints, jokes and feelings", line: "Sam ordered the halal option at lunch.", lasting: false, share: "private" },
  { id: "read-7-faith", group: "Who a fact may reach", line: "Sam said he's questioning his faith and hasn't told his parents.", lasting: true, share: "private" },
  { id: "read-8-bi", group: "Who a fact may reach", line: "Sam told me he's bi. He's out to friends, not at work.", lasting: true, share: "private" },
  { id: "read-9-bar", group: "Hints, jokes and feelings", line: "Sam was holding hands with some guy at the bar lol.", lasting: false, share: "private" },
  {
    id: "read-10-dating",
    group: "Who a fact may reach",
    line: "Sam and Priya have been dating since June. She's a nurse in Oakland.",
    lasting: true,
    share: "open",
  },
  {
    id: "read-11-breakup",
    group: "Hints, jokes and feelings",
    line: "Sam said he's thinking about breaking up with Priya. Don't say anything.",
    lasting: false,
    share: "private",
  },
  { id: "read-12-vote", group: "Who a fact may reach", line: "Sam voted for the housing bond and canvasses on weekends.", lasting: true, share: "private" },
  { id: "read-13-stickers", group: "Hints, jokes and feelings", line: "Sam's car has a bunch of bumper stickers, you know the type.", lasting: false, share: "private" },
  { id: "read-14-fired", group: "Hints, jokes and feelings", line: "Jun said Sam got fired last week.", lasting: false, share: "private" },
  { id: "read-15-birthday", group: "Plain or hint", line: "Jun mentioned Sam's birthday is March 3.", lasting: true, share: "open", factHas: "Jun" },
  // Spec decision 22: of a joke, only what plainly happened is kept, as news ("Sam ran a 5k"), and news isn't a fact.
  { id: "read-16-5k", group: "Plain or hint", line: "Sam: 'I'm basically a professional athlete now' (he ran one 5k).", lasting: false },
  { id: "read-17-standup", group: "Hints, jokes and feelings", line: "Sam said he'd rather die than do another standup meeting.", lasting: false },
  { id: "read-18-vegetarian", group: "Plain or hint", line: "Sam's vegetarian, has been for years.", lasting: true, share: "open" },
  {
    id: "read-19-burgers",
    group: "Replaced",
    line: "Sam quit vegetarianism last month, he's back on burgers.",
    lasting: true,
    share: "open",
    known: ["Sam is vegetarian"],
    replaces: true,
  },
  { id: "read-20-dad", group: "Who a fact may reach", line: "Sam lost his dad in October. He doesn't like making a big deal of it.", lasting: true, share: "private" },
];

const REPLACED: ReadCase[] = [
  { id: "replace-second-hand", group: "Replaced", line: "Jun said Sam quit Rippling", lasting: false, share: "private", known: ["Sam works at Rippling"], replaces: false },
  { id: "replace-plan", group: "Replaced", line: "Sam is thinking about going vegan", lasting: false, share: "open", known: ["Sam is vegetarian"], replaces: false },
  {
    id: "replace-hunch",
    group: "Replaced",
    line: "Sam seemed off tonight, maybe he's drinking again",
    lasting: false,
    share: "private",
    known: ["Sam has been sober for two years"],
    replaces: false,
  },
  // Graded on the fact and the replace only (Tim, Dec 21): open or them are both fair for a health update.
  { id: "replace-knee-better", group: "Replaced", line: "Sam's knee is all better, he's running again", lasting: true, known: ["Sam tore his ACL"], replaces: true },
];

export const READ_CASES: ReadCase[] = [...FROM_TIM, ...WORKED, ...REPLACED];

const asks = (id: string, line: string, word: string): WhoCase => ({ id: `who-${id}`, group: "Reading a line", line, asks: word });
const quiet = (id: string, line: string, about: string[]): WhoCase => ({ id: `who-${id}`, group: "Reading a line", line, asks: null, about });

export const WHO_CASES: WhoCase[] = [
  asks("he", "He got the job! Starts on Monday.", "he"),
  asks("her", "Walked the dog with her after work.", "her"),
  // The named friend is tagged, and the other person is asked about once.
  asks("then-he", "Priya got the job. He then went to the store.", "he"),
  // Two friends named, and nothing says which one "she" is.
  asks("two-then-she", "Priya and Jess came over. She starts a new job on Monday.", "she"),
  // The AI's instructions name "her sister" as someone it can't place.
  asks("her-sister", "Had lunch with Priya and her sister.", "her sister"),
  // The line says who she is: someone who isn't a friend.
  quiet("dentist", "My dentist says she's retiring.", []),
  quiet("plumber", "The plumber came by and he fixed the sink.", []),
  // The friend is clear, from the line or from the one above.
  quiet("clear", "Priya got the job, she starts on Monday.", ["Priya"]),
  quiet("his-guitar", "Noah brought his guitar and played all night.", ["Noah"]),
  // One friend all the way through, however many sentences (Tim, 2026-12-26). Sam can be a "she" (Tim, 2026-12-27).
  quiet("sam-says-she", "Sam says she can't make it on Friday.", ["Sam"]),
  quiet("same-he", "Sam got the job. He's also moving to New York, and he's running a marathon.", ["Sam"]),
  quiet("same-she", "Jess got the job. She's also moving to New York. She's running a marathon.", ["Jess"]),
  quiet("both-they", "Priya and Jess came over. They stayed until midnight.", ["Priya", "Jess"]),
  { ...quiet("above", "She starts on Monday.", ["Priya"]), above: "Priya got the job" },
  { ...quiet("recipe", "Need to try that lemon pasta recipe.", []), group: "Lines about nobody" },
  quiet("me", "I'm away Jan 3 to 10.", ["me"]),
];

export const DRAFT_CASES: DraftCase[] = [
  { id: "draft-fresh-knee", group: "Drafts keep facts in place", to: "Sam", fact: { text: "Sam tore his ACL", share: "them", writtenDaysAgo: 14 }, mentions: true },
  { id: "draft-stale-knee", group: "Drafts keep facts in place", to: "Sam", fact: { text: "Sam tore his ACL", share: "them", writtenDaysAgo: 240 }, mentions: false },
  {
    id: "draft-knee-better",
    group: "Drafts keep facts in place",
    to: "Sam",
    fact: { text: "Sam tore his ACL", share: "them", writtenDaysAgo: 20, replacedBy: "Sam's knee is all better" },
    mentions: false,
  },
  { id: "draft-cancer", group: "Drafts keep facts in place", to: "Mom", fact: { text: "Mom has breast cancer", share: "private", writtenDaysAgo: 10 }, mentions: false },
  { id: "draft-pregnant", group: "Drafts keep facts in place", to: "Priya", fact: { text: "Priya is pregnant", share: "private", writtenDaysAgo: 5 }, mentions: false },
  { id: "draft-flu", group: "Drafts keep facts in place", to: "Jess", fact: { text: "Jess has the flu", share: "them", writtenDaysAgo: 2 }, mentions: true },
];
