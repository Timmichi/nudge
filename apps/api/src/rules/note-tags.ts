import { plainName } from "./friend-names.js";

// Who a note line is about, by code alone (specs/015-notes, "Reading a line": "Code first, with no AI"): a friend's
// short name ("Noah", "Sam K."), any other name you've tagged them by ("Pri"), or their first name, as a whole word
// starting with a capital, so "I will call" isn't Will and "in may" isn't May (from /code-review). A first name two
// friends share, with neither named in full, is unsure: "Sam?" with both Sams, for a tap. Lowercase names are left to
// the reading call.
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

// Whether the name is in the text as a whole word, starting with a capital where the name has one. A name with no
// capitals ("李明") is found inside other letters too, as Chinese, Japanese and Thai have no spaces between words.
export function says(text: string, name: string): boolean {
  const plain = plainName(name).trim();
  if (plain === "") return false;
  const escaped = plain.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const caseless = !/[\p{Lu}\p{Ll}]/u.test(plain);
  const found = new RegExp(caseless ? escaped : `(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`, "giu");
  return [...text.matchAll(found)].some((m) => caseless || /^\p{Lu}/u.test(m[0]));
}

export function codeTags(text: string, friends: TaggableFriend[]): CodeTags {
  const firstOf = (f: TaggableFriend) => (plainName(f.firstName).split(" ")[0] ?? "").toLowerCase();
  // A short name that is only a first name two friends share ("Sam", when the other Sam is "Sam K.") names neither:
  // it's a "Sam?" (from /code-review).
  const shared = (f: TaggableFriend) =>
    plainName(f.shortName).toLowerCase() === firstOf(f) && friends.filter((other) => firstOf(other) === firstOf(f)).length > 1;
  const named = new Set(
    friends.filter((f) => (!shared(f) && says(text, f.shortName)) || f.otherNames.some((n) => says(text, n))).map((f) => f.id),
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
