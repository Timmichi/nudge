// A promise or reminder's line (docs/copy.md, "Names in sentences"; Tim, 2026-12-21): the thing, then the friend,
// once. "Text them" for Jane is "Text Jane", "Read poems" for Ingrid is "Read poems with Ingrid", and "Dinner with
// Noah" stays as it is. Code rules only, no AI. Coming up, the check-in, pings and Nudge's own notifications all show
// this line, so they match.
import { mentionedAt, plainName } from "./friend-names.js";
import type { CountsAs } from "./stars.js";

export interface Sentences {
  // Every friend: "Hotpot with Ingrid, Jane & Noah".
  sentence: string;
  // For one line: "Hotpot with Ingrid +2"; two friends read "Ingrid & Jane".
  shortSentence: string;
}

// Verbs a person follows straight away, before a word like "how" or at the end: "Ask Jane how the offer went".
const TAKES_A_PERSON = new Set(
  "ask text call message email facetime phone ring ping dm tell remind send write help thank congratulate invite wish show teach bring buy give lend"
    .split(" "),
);
// Verbs a person follows only before a word like "for" or at the end: "Meet Noah for coffee", but "See a movie with
// Noah".
const MEETS_A_PERSON = new Set("see meet visit hug join drive take surprise".split(" "));
// Words that can follow a person ("Text her back", "Meet for coffee"): after them, "her" is the person, not "her mom".
const AFTER_A_PERSON = new Set(
  "a an the about at for in on to with and or from after before back up out over again today tonight tomorrow soon later this next how what if when some"
    .split(" "),
);
// Words that start a thing, not a person: "See a movie" is with Noah.
const THINGS = new Set(["a", "an", "the", "some"]);
// Verbs that give someone something, so "her" after them is the person ("Bring her dinner", "Get her flowers"), and
// the name goes before the thing ("Bring Sam the book").
const GIVES = new Set("bring buy get give send make cook show tell text teach lend write wish".split(" "));
// Words that are someone's after "her": "Text her mom" is "Text Jane's mom".
const THEIR_OWN = new Set(
  "mom mum dad mother father parents sister brother family husband wife boyfriend girlfriend partner kids son daughter baby grandma grandpa friend friends boss birthday place house dog cat"
    .split(" "),
);
// Words that finish a verb rather than start what comes after a person: "Show up" is never "Show Sam up".
const PARTICLES = new Set(["up", "out"]);
// Other verbs a line may start with, so the check-in asks "Still want to read poems with Ingrid?" and not "Still want
// read poems…".
const OTHER_VERBS =
  "read think play go have get make cook bake watch walk run hike eat drink grab try do plan book pick drop study pray practice clean fix shop swim bike celebrate catch hang check share return pay order start finish learn listen look find set paint draw sing dance climb ski train work decorate wrap pack move host attend explore travel fly mail post film record rest sit stop keep"
    .split(" ");
const VERBS = new Set([...TAKES_A_PERSON, ...MEETS_A_PERSON, ...OTHER_VERBS]);

// What a line ends on that the name goes before: spaces, ".!?" and emoji ("Movie night with Jane!", "Hotpot with
// Ingrid 🍲").
const ENDING = /(?:[\s.!?…]|\p{Extended_Pictographic}|\p{Emoji_Modifier}|\u200D|\uFE0F)+$/u;
// A word: letters, with any apostrophes inside it ("she's").
const WORD = /\p{L}[\p{L}\p{M}'’]*/gu;

// "Sam", "Sam & Priya", "Sam, Priya & Leo".
export const joined = (names: string[]): string =>
  names.length <= 1 ? (names[0] ?? "") : `${names.slice(0, -1).join(", ")} & ${names.at(-1) ?? ""}`;
// One line's worth: two names, or the first and how many more ("Sam +2").
export const shortened = (names: string[]): string => (names.length <= 2 ? joined(names) : `${names[0] ?? ""} +${String(names.length - 1)}`);

// The first letter in capitals when its word is all lower case ("text Jane" is "Text Jane"; "iPhone" stays).
function capitalised(line: string): string {
  const first = line.match(/\p{L}[\p{L}\p{M}'’]*/u);
  if (first?.index === undefined || first[0] !== first[0].toLowerCase()) return line;
  const at = first.index;
  return `${line.slice(0, at)}${line.charAt(at).toUpperCase()}${line.slice(at + 1)}`;
}

interface Word {
  text: string;
  at: number;
}

// The line with `names` written out by `write` (every friend, or one line's worth).
function lineFor(title: string, names: string[], countsAs: CountsAs | null, write: (names: string[]) => string): string {
  const friends = names.map((name, i) => ({ id: String(i), shortName: name }));
  const plain = names.map(plainName);
  // A title that names them already stays; any friend it leaves out follows the last one it names ("Dinner with Noah
  // & Sam").
  const named = mentionedAt(title, friends);
  if (named.length > 0) {
    const last = named.reduce((a, b) => (b.at > a.at ? b : a));
    const end = last.at + plainName(last.friend.shortName).length;
    const others = plain.filter((_, i) => !named.some((n) => n.friend.id === String(i)));
    if (others.length === 0) return title;
    return `${title.slice(0, last.at)}${write([title.slice(last.at, end), ...others])}${title.slice(end)}`;
  }

  const who = write(plain);
  const words: Word[] = [...title.matchAll(WORD)].map((m) => ({ text: m[0], at: m.index }));
  const lower = (word: Word | undefined) => word?.text.toLowerCase();

  // him, her and them become the name; his, their and a "her" that is someone's become "Jane's"; she and he too, with
  // what's joined to them ("she's" is "Jane's"). "They" stays: "how Jane are" doesn't read.
  let swapped = title;
  for (const [i, word] of [...words.entries()].reverse()) {
    const [base = "", ...rest] = word.text.split(/(?=['’])/u);
    const said = base.toLowerCase();
    const next = lower(words[i + 1]);
    const gives = GIVES.has(lower(words[i - 1]) ?? "") && !THEIR_OWN.has(next ?? "");
    const persons = said === "her" && (next === undefined || AFTER_A_PERSON.has(next) || gives);
    const name =
      said === "them" || said === "him" || said === "she" || said === "he" || persons
        ? who
        : said === "his" || said === "their" || said === "her"
          ? `${who}'s`
          : null;
    if (name !== null) swapped = `${swapped.slice(0, word.at)}${name}${rest.join("")}${swapped.slice(word.at + word.text.length)}`;
  }
  if (swapped !== title) return swapped;

  // A verb that takes a person: the name goes straight after it when nothing follows or a word like "how" does ("Ask
  // Jane how the offer went"), or before the thing it gives ("Bring Sam the book"). A capital on the next word, with
  // nothing after it but a word like "about", says the title names someone already ("Call June"); a title in Title
  // Case says nothing.
  const [verb, next, third] = words;
  const verbWord = lower(verb) ?? "";
  const nextWord = lower(next);
  const titleCase = words.length > 2 && words.every((w) => w.text.charAt(0) !== w.text.charAt(0).toLowerCase());
  const capital = !titleCase && next !== undefined && next.text.charAt(0) !== nextWord?.charAt(0);
  const takes = TAKES_A_PERSON.has(verbWord);
  const meets = MEETS_A_PERSON.has(verbWord);
  if ((takes || meets) && capital && (third === undefined || AFTER_A_PERSON.has(lower(third) ?? ""))) return title;
  const before =
    nextWord === undefined ||
    (AFTER_A_PERSON.has(nextWord) && !THINGS.has(nextWord) && !PARTICLES.has(nextWord)) ||
    (takes && GIVES.has(verbWord) && (THINGS.has(nextWord) || nextWord === "that" || nextWord === "this"));
  if (verb !== undefined && !capital && (takes || meets) && before) {
    const after = verb.at + verb.text.length;
    return `${title.slice(0, after)} ${who}${title.slice(after)}`;
  }

  // Anything else: "with" them, or "for" them when it counts as Give, Help or Pray for them. The name goes before what the title ends
  // on.
  const ending = title.match(ENDING)?.[0] ?? "";
  const body = ending.length === title.length ? title : title.slice(0, title.length - ending.length);
  const tail = ending.length === title.length ? "" : ending.trimStart();
  // A title whose last "with" is followed by a name ("Coffee with Sam") adds them to it: "Coffee with Sam & Priya".
  // After a thing or a lower-case person ("Play with the dog", "Dinner with my mom"), "&" would join them to it ("the
  // dog & Sam"), so a comma starts their own "with": "Play with the dog, with Sam". Without the comma, "the dog with
  // Sam" reads as Sam's dog. A title in Title Case says nothing about names, so it gets the comma too.
  const lastWith = words.findLastIndex((w) => w.text.toLowerCase() === "with");
  const afterWith = lastWith === -1 ? undefined : words[lastWith + 1];
  const withAName = !titleCase && afterWith !== undefined && afterWith.text.charAt(0) !== afterWith.text.charAt(0).toLowerCase();
  const forThem = countsAs === "give" || countsAs === "help" || countsAs === "pray_for_them";
  // These say "for" even after a name: "Lunch with Sam" given to Priya is for Priya, not with Priya.
  const joiner = forThem ? " for" : withAName ? " &" : lastWith === -1 ? " with" : ", with";
  return `${body}${joiner} ${who}${tail === "" ? "" : tail.match(/^[.!?…]/u) ? tail : ` ${tail}`}`;
}

// The line for a title and the friends on it (saved names, in order; [] for a reminder that's Just me).
export function sentenceOf(title: string, names: string[], countsAs: CountsAs | null): Sentences {
  const words = capitalised(title.trim());
  if (names.length === 0) return { sentence: words, shortSentence: words };
  return { sentence: lineFor(words, names, countsAs, joined), shortSentence: lineFor(words, names, countsAs, shortened) };
}

// A promise's line on that friend's own page ("Kept your word: lunch", "Let go: call Leo"; specs/003-friends "Friend
// history"): their name only where the line needs it, as "with Leo" says nothing there. `names`: every friend you have,
// so "Noah's party" keeps its capital.
export function onTheirPage(title: string, name: string, countsAs: CountsAs | null, names: string[]): string {
  const words = capitalised(title.trim());
  const line = lineFor(words, [name], countsAs, joined);
  const body = words.replace(ENDING, "") || words;
  const added = line.startsWith(body) && /^(?:,? with| for| &) /u.test(line.slice(body.length));
  return midSentence(added && line !== words ? words : line, names);
}

// Words that keep their capital anywhere. "May" is left out: it starts "May need a lift" too.
const ALWAYS_CAPITAL = new Set(
  (
    "Monday Tuesday Wednesday Thursday Friday Saturday Sunday January February April June July August September October " +
    "November December Christmas Easter Halloween Thanksgiving Hanukkah Diwali Eid Ramadan Passover"
  ).split(" "),
);

// A line as it reads after other words: its first letter in lower case, unless it starts a friend's name, always has a
// capital ("Christmas dinner"), is "I", or its word has capitals of its own ("BBQ").
function midSentence(line: string, names: string[]): string {
  const first = line.match(/\p{L}[\p{L}\p{M}]*/u);
  const word = first?.[0] ?? "";
  const isName = names.some((name) => /^\p{L}[\p{L}\p{M}]*/u.exec(plainName(name))?.[0] === word);
  if (first?.index === undefined || isName || ALWAYS_CAPITAL.has(word) || word === "I" || word.slice(1) !== word.slice(1).toLowerCase()) return line;
  return `${line.slice(0, first.index)}${line.charAt(first.index).toLowerCase()}${line.slice(first.index + 1)}`;
}

// The check-in's question under a No (spec F7): "Still want to text Jane?", or "Still want hotpot with Ingrid?" when the
// line doesn't start with a verb.
export function stillWantOf(sentence: string, names: string[]): string {
  const line = sentence.replace(/[.!?…]+$/u, "");
  const word = line.match(/\p{L}[\p{L}\p{M}]*/u)?.[0] ?? "";
  const lowered = midSentence(line, names);
  return VERBS.has(word.toLowerCase()) ? `Still want to ${lowered}?` : `Still want ${lowered}?`;
}
