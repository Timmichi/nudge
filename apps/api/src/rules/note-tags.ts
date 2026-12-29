import { plainName } from "./friend-names.js";

// Who a note line is about, by code alone (specs/015-notes, "Reading a line": "Code first, with no AI"): a friend's
// short name ("Noah", "Sam K."), any other name you've tagged them by ("Pri"), or their first name, as a whole word,
// in lower case too (Tim, 2026-12-28). A name that is also a word needs its capital, so "I will call" isn't Will and
// "in may" isn't May, and so does a name learned from a hand tag, often a word too ("Call" for Callum; both from
// /code-review). A first name two friends share, with neither named in full, is unsure:
// "Sam?" with both Sams, for a tap.
export interface TaggableFriend {
  id: string;
  shortName: string;
  firstName: string;
  otherNames: string[];
  // Only for learnedName: a friend's last name is a name code knows.
  lastName?: string | null;
}

export interface CodeTags {
  friendIds: string[];
  unsure: { said: string; friendIds: string[] }[];
}

// First names that are also ordinary words, and names that could be someone else's ("Priya's mom" isn't your Mom). The
// phone has the same list (NamedFriend.swift, with the first two lines here in NoteNames.swift).
const NAMES_THAT_ARE_WORDS = new Set(
  ("jan mom mum mama mommy mummy mother dad daddy papa pop father grandma grandpa granny gran nan nana grandad aunt " +
    "auntie uncle cousin sis sister bro brother babe baby wife husband coach can dot he kit min norm ran won " +
    "april may june august ace amber an angel art ash autumn baker basil bay bill bliss blue bob bud buddy candy " +
    "case cash chance charity chase chip christian clay cliff cooper coral crystal daisy dale dawn dean destiny do " +
    "drew duke eve faith fern forest frank gene ginger glen grace grant guy happy harmony harper hazel heath heather " +
    "holly honey hope hunter iris ivy jade jay jewel joy justice king kitty lane lance lark lily long love major mark " +
    "mason max melody mercy miles miller misty my nick ocean olive page paris parker pat patience pearl peg penny " +
    "pepper pierce piper poppy prince princess rain ray red rich river rob robin rocky rose ruby sage sandy scout " +
    "skip sky so song star sue summer sun sunday sunny taylor trinity trip van victor violet wade walker west will " +
    "winter wren young").split(" "),
);

// Whether the name is in the text as a whole word, with a capital when it's also an ordinary word. The pieces of
// "don't" and "I'm" aren't words, so neither is Don or M. A name with no capitals ("李明") is found inside other
// letters too, as Chinese, Japanese and Thai have no spaces between words.
export function says(text: string, name: string, needsCapital = NAMES_THAT_ARE_WORDS.has(plainName(name).trim().toLowerCase())): boolean {
  const plain = plainName(name).trim();
  if (plain === "") return false;
  const escaped = plain.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const caseless = !/[\p{Lu}\p{Ll}]/u.test(plain);
  const found = new RegExp(caseless ? escaped : `(?<![\\p{L}\\p{N}]|\\p{L}['’])${escaped}(?![\\p{L}\\p{N}]|['’]t(?!\\p{L}))`, "giu");
  return [...text.matchAll(found)].some((m) => caseless || !needsCapital || /^\p{Lu}/u.test(m[0]));
}

export function codeTags(text: string, friends: TaggableFriend[]): CodeTags {
  const firstOf = (f: TaggableFriend) => (plainName(f.firstName).split(" ")[0] ?? "").toLowerCase();
  // A short name that is only a first name two friends share ("Sam", when the other Sam is "Sam K.") names neither:
  // it's a "Sam?" (from /code-review).
  const shared = (f: TaggableFriend) =>
    plainName(f.shortName).toLowerCase() === firstOf(f) && friends.filter((other) => firstOf(other) === firstOf(f)).length > 1;
  const named = new Set(
    friends.filter((f) => (!shared(f) && says(text, f.shortName)) || f.otherNames.some((n) => says(text, n, true))).map((f) => f.id),
  );
  // First names said in the line, with the friends who have each.
  const byFirst = new Map<string, TaggableFriend[]>();
  for (const friend of friends) {
    const first = plainName(friend.firstName).split(" ")[0] ?? "";
    if (!says(text, first)) continue;
    const key = first.toLowerCase();
    byFirst.set(key, [...(byFirst.get(key) ?? []), friend]);
  }
  const unsure: CodeTags["unsure"] = [];
  for (const sharing of byFirst.values()) {
    if (sharing.some((f) => named.has(f.id))) continue;
    const [only] = sharing;
    if (sharing.length === 1 && only !== undefined) named.add(only.id);
    // At most 40 characters, as note_tags.said holds.
    else unsure.push({ said: Array.from(plainName(only?.firstName ?? "").split(" ")[0] ?? "").slice(0, 40).join(""), friendIds: sharing.map((f) => f.id) });
  }
  return { friendIds: friends.filter((f) => named.has(f.id)).map((f) => f.id), unsure };
}

// Everyday words that start names ("The" for Theo, "And" for Andrew): never learned as one (from /code-review).
const EVERYDAY = new Set(
  "the and but for not you she her his him they them this that then than when what with was were will can did had has have our out its are also just jan feb mar apr may jun jul aug sep oct nov dec mon tue wed thu fri sat sun".split(" "),
);

// The name a hand tag teaches (Tim, 2026-12-21): the one capitalised word in the line, 3 letters or more, that starts
// the friend's first or last name ("Pri" for Priya Shah) and isn't an everyday word or a name code already knows
// (any friend's names, last names included). Null when there's none or more than one, so "Paris" is never learned
// for Priya and "Bob" isn't for Robert.
export function learnedName(text: string, friend: { firstName: string; lastName: string | null }, friends: TaggableFriend[]): string | null {
  const names = [friend.firstName, friend.lastName ?? ""].map((n) => plainName(n).toLowerCase()).filter((n) => n !== "");
  const known = new Set(
    friends.flatMap((f) =>
      [plainName(f.shortName), plainName(f.firstName), plainName(f.lastName ?? ""), ...f.otherNames].map((n) => n.trim().toLowerCase()),
    ),
  );
  const words = new Set([...text.matchAll(/(?<![\p{L}\p{N}])\p{Lu}\p{L}+(?![\p{L}\p{N}])/gu)].map((m) => m[0]));
  const found = [...words].filter((w) => {
    const word = w.toLowerCase();
    return Array.from(word).length >= 3 && !EVERYDAY.has(word) && !known.has(word) && names.some((n) => n.startsWith(word));
  });
  const [only] = found;
  return found.length === 1 && only !== undefined ? only : null;
}
