import { mentionedIn, plainName } from "./friend-names.js";

// Who a note line is about, by code alone (specs/015-notes, "Reading a line": "Code first, with no AI"): a friend's
// short name as a whole word (mentionedIn), any other name you've tagged them by ("Pri"), or their first name. A first
// name two friends share, with neither named in full, is unsure: "Sam?" with both Sams, for a tap.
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

const asWord = (name: string): RegExp =>
  new RegExp(`(?<![\\p{L}\\p{N}])${name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")}(?![\\p{L}\\p{N}])`, "iu");

export function codeTags(text: string, friends: TaggableFriend[]): CodeTags {
  const named = new Set(mentionedIn(text, friends).map((f) => f.id));
  for (const friend of friends) {
    if (friend.otherNames.some((name) => name.trim() !== "" && asWord(plainName(name)).test(text))) named.add(friend.id);
  }
  // First names said in the line, with the friends who have each.
  const byFirst = new Map<string, TaggableFriend[]>();
  for (const friend of friends) {
    const first = plainName(friend.firstName).split(" ")[0] ?? "";
    if (first === "" || !asWord(first).test(text)) continue;
    const key = first.toLowerCase();
    byFirst.set(key, [...(byFirst.get(key) ?? []), friend]);
  }
  const unsure: CodeTags["unsure"] = [];
  for (const sharing of byFirst.values()) {
    if (sharing.some((f) => named.has(f.id))) continue;
    const [only] = sharing;
    if (sharing.length === 1 && only !== undefined) named.add(only.id);
    else unsure.push({ said: plainName(sharing[0]?.firstName ?? "").split(" ")[0] ?? "", friendIds: sharing.map((f) => f.id) });
  }
  return { friendIds: friends.filter((f) => named.has(f.id)).map((f) => f.id), unsure };
}
