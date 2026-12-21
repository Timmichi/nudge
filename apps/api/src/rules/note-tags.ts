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
}

export interface CodeTags {
  friendIds: string[];
  unsure: { said: string; friendIds: string[] }[];
}

// Whether the name is in the text as a whole word, starting with a capital where the name has one. A name with no
// capitals ("李明") is found inside other letters too, as Chinese, Japanese and Thai have no spaces between words.
function says(text: string, name: string): boolean {
  const plain = plainName(name).trim();
  if (plain === "") return false;
  const escaped = plain.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  const caseless = !/[\p{Lu}\p{Ll}]/u.test(plain);
  const found = new RegExp(caseless ? escaped : `(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`, "giu");
  return [...text.matchAll(found)].some((m) => caseless || /^\p{Lu}/u.test(m[0]));
}

export function codeTags(text: string, friends: TaggableFriend[]): CodeTags {
  const named = new Set(friends.filter((f) => says(text, f.shortName) || f.otherNames.some((n) => says(text, n))).map((f) => f.id));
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
    else unsure.push({ said: plainName(only?.firstName ?? "").split(" ")[0] ?? "", friendIds: sharing.map((f) => f.id) });
  }
  return { friendIds: friends.filter((f) => named.has(f.id)).map((f) => f.id), unsure };
}
