// Whether Nudge's words give a number it wasn't given (specs/010-nudge-agent, "How Nudge answers": numbers come from
// look-ups and what was sent, never from Claude). A plain function, so a count it made up never shows, whatever the
// model writes.
import { weekdayOf } from "./day-words.js";
import { daysSaid, withoutNames } from "./said-when.js";
import { addDays } from "./today.js";

const MONTH = "(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)";
// "June 15 times" and "June 15 promises" count something: no date there.
const NOT_COUNTED = "(?!\\s+(?:times|promises|friends|notes)\\b)";
const TO = "\\s*(?:-|–|to|or|and)\\s*";
// The other days said with a date: "Dec 26 and 27", "Dec 26-28", "Dec 26, 27 and 28".
const MORE_DAYS = `(?:(?:,\\s*\\d{1,2}(?:st|nd|rd|th)?)*,?${TO}\\d{1,2}(?:st|nd|rd|th)?)?`;
const LONG = "\\d+(?:\\.\\d+)?";
// Numbers that count nothing Nudge looked up: a contact marker, a clock time ("6-8pm" too), a date, a price, how long
// something takes ("30 minutes"), when to be reminded ("2 days before", "in 2 weeks"), and the rest of a long list ("and
// 6 more"), the one sum Nudge may do.
const NOT_COUNTS = [
  /\[(?:email|phone) \d+\]/gi,
  new RegExp(`\\b(?:\\d{1,2}(?::\\d{2})?${TO})?\\d{1,2}(?::\\d{2})?\\s*(?:am|pm|a\\.m\\.|p\\.m\\.|o'clock)(?![a-z])`, "gi"),
  /\b\d{1,2}:\d{2}\b/g,
  /\b(?:at|by|around|until|till)\s+(?:1[0-2]|[1-9])\b(?!\s*(?:%|\w))/gi,
  // "at 7 on Friday", "at 7 with Noah"; never "you're at 9 for the year" or "your streak is at 9 and growing".
  /(?<!\b(?:you're|are|now|still|streak|total|count|average)\b[^.!?\n]*)\bat\s+(?:1[0-2]|[1-9])\s+(?=(?:with|and|or|but|if|then|on|today|tonight|tomorrow|(?:(?:this|next)\s+)?(?:(?:mon|tues|wednes|thurs|fri|satur|sun)day|morning|afternoon|evening))\b)/gi,
  // Help lines.
  /\b(?:911|988|741741)\b/g,
  new RegExp(`\\b${MONTH}\\.?\\s+\\d{1,2}(?:st|nd|rd|th)?${MORE_DAYS}(?:,?\\s+\\d{4})?\\b${NOT_COUNTED}`, "gi"),
  new RegExp(`\\b\\d{1,2}(?:st|nd|rd|th)?\\s+(?:of\\s+)?${MONTH}\\b`, "gi"),
  new RegExp(`\\bthe\\s+\\d{1,2}(?:st|nd|rd|th)(?:${TO}(?:the\\s+)?\\d{1,2}(?:st|nd|rd|th))?\\b`, "gi"),
  /[$£€]\s?\d+(?:[,.]\d+)*|\b\d+\s+(?:dollars?|bucks)\b/gi,
  new RegExp(`\\b(?:${LONG}${TO})?${LONG}[-\\s]+(?:min(?:ute)?s?|hours?)\\b`, "gi"),
  /\b\d+\s+(?:days?|weeks?)\s+(?:before|ahead|early)\b/gi,
  /\bin\s+\d+\s+(?:minutes?|hours?|days?|weeks?|months?)\b/gi,
  /\band\s+\d+\s+(?:more|others?)\b/gi,
];
export const withoutOthers = (text: string): string => NOT_COUNTS.reduce((left, pattern) => left.replace(pattern, " "), text);
// Whole numbers, "1,200" as one; never the one in a label ("f2").
const NUMBER = /(?<![\p{L}\p{N}])\d+(?:,\d{3})*/gu;
export const numbersIn = (text: string): number[] => [...text.matchAll(NUMBER)].map(([said]) => Number(said.replaceAll(",", "")));
// A count in words ("twelve promises"), as the number it is. Friends and other things only from six: up to five, Nudge
// names each one ("Two friends like sushi: Priya and Sam"), so you can count them yourself. Any other number in words says
// too little to check. In what the model read, every number word counts.
const ONES = "one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen".split(" ");
const TENS = "twenty thirty forty fifty sixty seventy eighty ninety".split(" ");
// Two to ninety-nine.
const IN_WORDS = [...ONES, ...TENS.flatMap((ten) => [ten, ...ONES.slice(0, 9).map((one) => `${ten}-${one}`)])].slice(1);
// "twenty-five" is tried before "twenty".
const oneOf = (words: string[]): string => words.toReversed().join("|");
const COUNTED = new RegExp(`(?<![-\\w])(?:(${oneOf(IN_WORDS)})(?=\\s+(?:times|promises)\\b)|(${oneOf(IN_WORDS.slice(4))})(?=\\s+(?:friends|notes|reminders)\\b))`, "gi");
const ANY_WORD = new RegExp(`\\b(?:${oneOf(IN_WORDS)})\\b`, "gi");
const inDigits = (text: string, words: RegExp): string => text.replace(words, (word) => String(IN_WORDS.indexOf(word.toLowerCase()) + 2));
// A question suggests ("Want 7, with a reminder at 5?"), so its numbers claim nothing. What it says before it asks does
// ("You've made 15 promises with Noah, want to see them?"), so that part stays.
const ASKS = "(?:want|should|shall|would|could|can|do|does|did|is|are|how|what|which|when|who|where|maybe)\\b";
const ASKED_FIRST = new RegExp(`^\\s*${ASKS}`, "i");
const ASKED_AFTER = new RegExp(`(?:[,;:]|\\s[-–—])\\s*(?:(?:and|but|so|or)\\s+)?${ASKS}`, "i");
const withoutQuestions = (text: string): string =>
  text.replace(/(?:[^.!?\n]|\.(?=\d))*\?/g, (question) => {
    const asks = ASKED_FIRST.test(question) ? -1 : question.search(ASKED_AFTER);
    return asks === -1 ? " " : `${question.slice(0, asks)}. `;
  });

// Advice suggests too ("Invite 2 or 3 friends.", "I'd go with 7, so there's time"), up to its first comma, unless it says
// what is so ("Ask Noah about the 15 promises you've made", "Invite the 12 friends who like sushi", "Book club has 14").
const SUGGESTS =
  /(?<=^\s*|[.!?,;\n–—]\s*)(?:(?:maybe|or|so|then|and|but)\s+)?(?:I'd (?:go|pick|aim|start|try|ask|invite|book|keep|bring)|you could|let's|try|invite|ask|bring|pick|book|call|text|go (?:with|for)|aim for|make it|keep it|give it)\b[^.!?,;:\n–—]*/gi;
const SAYS_SO = /\b(?:you've|has|have|you (?:made|kept|met|saw|missed)|since|because|last|this year|ask\b.*\babout \d+|(?:days|weeks|months|years)|times|promises|reminders?|notes?|stars?|catch-?ups?|streak|(?:the|your|all|these|those)\s+\d+)\b/i;
const withoutAdvice = (text: string): string => text.replace(SUGGESTS, (advice) => (SAYS_SO.test(advice) ? advice : " "));

// "3 days from now", checked against today: right when it lands on the day its part of the sentence names, or, with none
// named, on a day the model read. One that contradicts the day named is wrong whatever else was read. Weeks are rounded, as
// people say them: Jan 9 is "about 2 weeks away" on Dec 23.
const EXACT_DAY = new RegExp(`\\b(?:tomorrow|the \\d|${MONTH}\\.?\\s+\\d)`, "i");
const FROM_NOW = /\b(\d+)\s+(days?|weeks?)\s+(?:from (?:now|today)|away|until)\b/gi;
function withoutDayCounts(text: string, given: Set<string>, today: string): { text: string; wrong: number[] } {
  const wrong: number[] = [];
  const parts = text.split(/(?<=[.!?\n])|(?<=,)(?=\s+(?!(?:(?:which|that)(?:'s| is)\s+)?(?:about |only |just )?\d))|(?=\b(?:and|but|so)\s+(?!(?:that|it)(?:'s| is)\b))/i);
  const checked = parts.map((part) =>
    part.replace(FROM_NOW, (said, count: string, unit: string, at: number) => {
      const weeks = unit.toLowerCase().startsWith("week");
      const ahead = Number(count) * (weeks ? 7 : 1);
      if (ahead > 3660) return said;
      const lands = (weeks ? [-3, -2, -1, 0, 1, 2, 3] : [0]).map((off) => addDays(today, ahead + off));
      // "10 days until the wedding, so lunch on Friday" counts to the wedding, so only the words right after "until". A
      // comma starts a new part, unless the count itself follows ("on Friday, 3 days from now").
      const [after = ""] = part.slice(at + said.length).split(",");
      const named = said.endsWith("until") ? after : part;
      const days = daysSaid(named, today).filter((day) => day !== today);
      if (days.length === 0) return lands.some((day) => given.has(day)) ? " " : said;
      // "Friday" is the nearest one unless something read is on a later one.
      const later = !EXACT_DAY.test(named);
      if (days.some((day) => lands.some((l) => l === day || (later && given.has(l) && weekdayOf(l) === weekdayOf(day))))) return " ";
      wrong.push(Number(count));
      return " ";
    }),
  );
  return { text: checked.join(""), wrong };
}

// "late April 2027" is a date, from this month on. One gone by says what happened ("You last saw Noah in March 2019"), so
// its year must be one the model read.
const MONTHS = "jan feb mar apr may jun jul aug sep oct nov dec".split(" ");
const MONTH_AND_YEAR = new RegExp(`\\b(${MONTH})\\.?\\s+(20\\d{2})\\b(?!\\s+(?:times|promises|friends|notes|stars|reminders|nudges|pips|catch-?ups)\\b)`, "gi");
const withoutMonthsAhead = (text: string, today: string): string =>
  text.replace(MONTH_AND_YEAR, (said, month: string, year: string) => {
    const at = `${year}-${String(MONTHS.indexOf(month.slice(0, 3).toLowerCase()) + 1).padStart(2, "0")}`;
    return at >= today.slice(0, 7) ? " " : said;
  });

// What the model read has numbers that are no answer: a note's own number, and the day and month of a date or a month
// (its year stays, "since 2025").
const IN_DATA: [RegExp, string][] = [
  [/"note":\d+/g, " "],
  [/\b(\d{4})-\d{2}(?:-\d{2})?\b/g, "$1"],
  [/\b\d{2}:\d{2}\b/g, " "],
];

const sentences = (text: string): string[] => text.split(/(?<=[.!?\n])(?!\d)/);

// Whether a number in a sentence explains how Nudge works: `soFar` is the answer up to the sentence's end, `all` the whole.
export type FromGuide = (sentence: string, number: RegExpExecArray, soFar: string, all: string) => boolean;

// `given` is everything the model read: the message, the chat, the notes and what the look-ups found. `names` is your
// friends' names, so the 3 in "Mike 3" is no count, and backs up none. `fromGuide` says which numbers explain how Nudge
// works (guide-numbers.ts).
export function numbersNotGiven(
  words: string,
  given: string[],
  today: string,
  names: string[] = [],
  fromGuide: FromGuide = () => false,
): number[] {
  const daysRead = new Set(given.flatMap((text) => text.match(/\b\d{4}-\d{2}-\d{2}\b/g) ?? []));
  const { text, wrong } = withoutDayCounts(withoutQuestions(inDigits(withoutNames(words.replaceAll("’", "'"), names), COUNTED)), daysRead, today);
  const said = withoutOthers(withoutMonthsAhead(withoutAdvice(text), today));
  const known = new Set(given.flatMap((read) => numbersIn(IN_DATA.reduce((data, [pattern, to]) => data.replace(pattern, to), inDigits(withoutNames(read, names), ANY_WORD)))));
  const made = sentences(said).flatMap((sentence, i, all) => {
    const soFar = all.slice(0, i + 1).join("");
    return [...sentence.matchAll(NUMBER)].filter((number) => !fromGuide(sentence, number, soFar, said)).flatMap(([number]) => numbersIn(number));
  });
  return [...wrong, ...made.filter((number) => !known.has(number))];
}
