// Whether a text Nudge drafts repeats a note line it may not use (spec 015 decision 22, "In the chat"). The prompt
// tells the model which lines a draft may use; this is code's check after the answer, so the prompt isn't the only
// guard. A draft repeats a line when it shares, with that line:
// - 3 words in a row, 2 of them distinctive ("new job hunt"; "out for dinner" is an everyday plan), or
// - one word that names something: a word capitalised away from a sentence's start, in the line or the draft
//   (Lexapro, ACL, Catholic), or a word from SENSITIVE (chemo, depression, pregnant).
// A word is distinctive when it isn't a common word, a day or month, a friend's name, or in `free`: your own words in
// the chat and the lines the draft may use. So "Dinner with Sam on Friday" never trips over a private line that
// starts the same way, and "call Sam after his chemo" stays yours to send.

// Everyday words that say nothing on their own.
const COMMON = new Set(
  `a an the and or but if so of to in on at for with from by about as into than then too also very really just
  is are was were be been being am do does did done have has had will would can could should may might must
  i me my you your he him his she her they them their we us our it its this that these those there here
  what when where who why how not no yes all any some more most much many one two new old up down out over
  after before again get got go goes going went see saw say said tell told ask asked call called come came
  make made take took like back last next week day today tonight tomorrow yesterday time`.split(/\s+/),
);
const DAYS = new Set(
  `monday tuesday wednesday thursday friday saturday sunday mon tue tues wed thu thur thurs fri sat sun mondays
  tuesdays wednesdays thursdays fridays saturdays sundays january february march april may june july august
  september october november december jan feb mar apr jun jul aug sep sept oct nov dec`.split(/\s+/),
);
// Words that name health, sexuality, religion, politics or a death, in lower case: catching one doesn't need a capital.
const SENSITIVE = new Set(
  `depression depressed anxiety bipolar adhd autism autistic cancer chemo chemotherapy tumor tumour diabetes diabetic
  hiv diagnosed diagnosis therapy therapist antidepressant antidepressants medication meds rehab sober relapse
  pregnant pregnancy miscarriage ivf fertility gay lesbian bi bisexual queer trans transgender church mosque synagogue
  temple christian muslim jewish catholic mormon hindu buddhist democrat republican funeral died`.split(/\s+/),
);

// A text's words in lower case, each with whether it starts a sentence; "Sam's" and "Sam’s" are "sam".
function wordsOf(text: string): { word: string; starts: boolean; capital: boolean }[] {
  // Not after a title or a short form ("Dr. Kaplan", "St. Louis"), as tell.ts splits an idea's details.
  return text.split(/(?<!\b(?:Dr|Mr|Mrs|Ms|St|Mt|Jr|Sr|vs|No)\.)(?<=[.!?])\s+/).flatMap((sentence) =>
    [...sentence.replaceAll("’", "'").matchAll(/[\p{L}\p{N}']+/gu)].map((found, i) => ({
      word: found[0].toLowerCase().replace(/'s$/u, "").replace(/'+$/u, ""),
      starts: i === 0,
      capital: /^\p{Lu}/u.test(found[0]),
    })),
  );
}

// `free`: your own words and the lines the draft may use, as one text. `names`: your friends' names.
export function repeatsLine(draft: string, line: string, { free, names }: { free: string; names: string[] }): boolean {
  const ordinary = new Set([...wordsOf(free), ...names.flatMap(wordsOf)].map((w) => w.word));
  const distinctive = (word: string) => !COMMON.has(word) && !DAYS.has(word) && !ordinary.has(word);
  const draftWords = wordsOf(draft);
  const said = draftWords.map((w) => w.word);
  const lineWords = wordsOf(line);
  // A name: capitalised away from a sentence's start in either, so "Lexapro since March" as the line's start counts.
  const named = new Set([...lineWords, ...draftWords].filter((w) => w.capital && !w.starts).map((w) => w.word));
  const naming = lineWords.filter((w) => distinctive(w.word) && (SENSITIVE.has(w.word) || named.has(w.word)));
  if (naming.some((w) => said.includes(w.word))) return true;
  const runs = new Set(said.slice(2).map((_, i) => said.slice(i, i + 3).join(" ")));
  return lineWords.slice(2).some((_, i) => {
    const run = lineWords.slice(i, i + 3).map((w) => w.word);
    return run.filter(distinctive).length >= 2 && runs.has(run.join(" "));
  });
}
