// Whether Nudge's words give a number it wasn't given (specs/010-nudge-agent, "How Nudge answers": numbers come from
// look-ups and what was sent, never from Claude). A plain function, so a count it made up never shows, whatever the
// model writes.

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
  new RegExp(`\\b${MONTH}\\.?\\s+\\d{1,2}(?:st|nd|rd|th)?${MORE_DAYS}(?:,?\\s+\\d{4})?\\b${NOT_COUNTED}`, "gi"),
  new RegExp(`\\b\\d{1,2}(?:st|nd|rd|th)?\\s+(?:of\\s+)?${MONTH}\\b`, "gi"),
  new RegExp(`\\bthe\\s+\\d{1,2}(?:st|nd|rd|th)(?:${TO}(?:the\\s+)?\\d{1,2}(?:st|nd|rd|th))?\\b`, "gi"),
  /[$£€]\s?\d+(?:[,.]\d+)*|\b\d+\s+(?:dollars?|bucks)\b/gi,
  new RegExp(`\\b(?:${LONG}${TO})?${LONG}[-\\s]+(?:min(?:ute)?s?|hours?)\\b`, "gi"),
  /\b\d+\s+(?:days?|weeks?)\s+(?:before|ahead|early)\b/gi,
  /\bin\s+\d+\s+(?:minutes?|hours?|days?|weeks?|months?)\b/gi,
  /\band\s+\d+\s+(?:more|others?)\b/gi,
];
// Whole numbers, "1,200" as one; never the one in a label ("f2").
const NUMBER = /(?<![\p{L}\p{N}])\d+(?:,\d{3})*/gu;
const numbersIn = (text: string): number[] => [...text.matchAll(NUMBER)].map(([said]) => Number(said.replaceAll(",", "")));
// A count in words ("twelve promises"), as the number it is. Any other number in words says too little to check.
const IN_WORDS = "two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen twenty".split(" ");
const COUNTED = new RegExp(`\\b(${IN_WORDS.join("|")})(?=\\s+(?:times|promises)\\b)`, "gi");
const inDigits = (text: string): string => text.replace(COUNTED, (word) => String(IN_WORDS.indexOf(word.toLowerCase()) + 2));
// A question suggests ("Want 7, with a reminder at 5?"), so its numbers claim nothing. What it says before it asks does
// ("You've made 15 promises with Noah, want to see them?"), so that part stays.
const ASKS = "(?:want|should|shall|would|could|can|do|does|did|is|are|how|what|which|when|who|where|maybe)\\b";
const ASKED_FIRST = new RegExp(`^\\s*${ASKS}`, "i");
const ASKED_AFTER = new RegExp(`(?:[,;:]|\\s[-–—])\\s*(?:(?:and|but|so|or)\\s+)?${ASKS}`, "i");
const statements = (text: string): string =>
  text.replace(/(?:[^.!?\n]|\.(?=\d))*\?/g, (question) => {
    const asks = ASKED_FIRST.test(question) ? -1 : question.search(ASKED_AFTER);
    return asks === -1 ? " " : `${question.slice(0, asks)}. `;
  });

// What the model read has numbers that are no answer: a note's own number, and the day and month of a date or a month
// (its year stays, "since 2025").
const IN_DATA: [RegExp, string][] = [
  [/"note":\d+/g, " "],
  [/\b(\d{4})-\d{2}(?:-\d{2})?\b/g, "$1"],
  [/\b\d{2}:\d{2}\b/g, " "],
];

// `given` is everything the model read: the message, the chat, the notes and what the look-ups found.
export function numbersNotGiven(words: string, given: string[]): number[] {
  const said = NOT_COUNTS.reduce((text, pattern) => text.replace(pattern, " "), statements(inDigits(words.replaceAll("’", "'"))));
  const known = new Set(given.flatMap((text) => numbersIn(IN_DATA.reduce((data, [pattern, to]) => data.replace(pattern, to), inDigits(text)))));
  return numbersIn(said).filter((number) => !known.has(number));
}
