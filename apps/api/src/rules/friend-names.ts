// Friends' names in words (specs/010-nudge-agent, "The AI calls"): the plain name a sentence uses, the friends a
// message names, and the shortlist of friends sent with a chat message. The model picks which friend a name means
// (Tim, 2026-12-20: "yes switch to the ai picking the friend").

export interface NamedFriend {
  id: string;
  shortName: string;
}

// How many letters to add, take out, change or swap with the one beside it to turn one word into the other.
function edits(a: string, b: string): number {
  const x = Array.from(a);
  const y = Array.from(b);
  // table[i][j]: the edits from the first i letters of a to the first j letters of b.
  const table = Array.from({ length: x.length + 1 }, (_, i) => Array.from({ length: y.length + 1 }, (_, j) => (i === 0 ? j : i)));
  const at = (i: number, j: number): number => table[i]?.[j] ?? 0;
  for (let i = 1; i <= x.length; i += 1) {
    for (let j = 1; j <= y.length; j += 1) {
      let best = Math.min(at(i - 1, j) + 1, at(i, j - 1) + 1, at(i - 1, j - 1) + (x[i - 1] === y[j - 1] ? 0 : 1));
      if (i > 1 && j > 1 && x[i - 1] === y[j - 2] && x[i - 2] === y[j - 1]) best = Math.min(best, at(i - 2, j - 2) + 1);
      const row = table[i];
      if (row !== undefined) row[j] = best;
    }
  }
  return at(x.length, y.length);
}

// A whole emoji as the Unicode emoji list has it (\p{RGI_Emoji}): pictographs with their skin tones, joiners and
// variation selectors, flags and keycaps, one at a time. Made with RegExp, as the "v" flag it needs is newer than the
// TypeScript target; Node 22 runs it.
const EMOJI = new RegExp("\\p{RGI_Emoji}", "gv");
// What an emoji leaves when it isn't on that list ("❤" without its variation selector, a lone skin tone or flag
// letter), and decorative symbols (\p{So}: ♡ ★).
// Joiners, keycaps and variation selectors one by one, as they join with the letter before them. A joiner between
// letters stays: Sinhala and Malayalam write words with it ("ශ්‍රී"; from /code-review).
const LEFT_OVER =
  /\p{Extended_Pictographic}|\p{Emoji_Modifier}|\p{Regional_Indicator}|\p{So}|(?<![\p{L}\p{M}])\u200D|\u200D(?!\p{L})|\u20E3|\uFE0E|\uFE0F|[\u{E0020}-\u{E007F}]/gu;

// The name as it reads in a sentence (docs/copy.md, "Names in sentences"; Tim, 2026-12-20): "Rachel ❤️" is "Rachel"
// in "Take a break from Rachel?". Emoji and decorative symbols are taken out and the spaces tidied. A name with no
// letter or number left ("🐶") stays as saved. Labels (a friend's page title, a chip) show the saved name instead.
export function plainName(name: string): string {
  const plain = name.replace(EMOJI, " ").replace(LEFT_OVER, " ").replace(/\s+/gu, " ").trim();
  return /[\p{L}\p{N}]/u.test(plain) ? plain : name.trim();
}

// Words for finding a friend's notes, without the friends' own names, which most of their lines hold ("Noah's").
export function withoutNames(text: string, names: string[]): string {
  const theirs = new Set(names.flatMap((name) => `${plainName(name)} ${name}`.toLowerCase().split(/\s+/)));
  return text
    .split(/[^\p{L}\p{N}']+/u)
    .filter((word) => !theirs.has(word.toLowerCase().replace(/'s$/, "")))
    .join(" ");
}

// A pattern for a name as whole words; one with no capitals ("李明") anywhere in the words, as Chinese, Japanese and Thai
// have no spaces between words ("给李明打电话"). `letters`: the name to judge that by, when `name` has a marker in it.
export function edged(name: string, letters = name): string {
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return /\p{L}/u.test(letters) && !/[\p{Lu}\p{Ll}]/u.test(letters) ? escaped : `(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`;
}

// A name for matching: plain (plainName), in lower case.
const plain = (name: string): string => plainName(name).toLowerCase();

// The friends whose saved name, as a plain name, is in the words as a whole name ("Noah", "Noah's", "Sam K.", "Rachel"
// for "Rachel ❤️"), in the order of your friends, names two friends share included: which friend a message is about,
// for the notes sent with it (agent.ts). A name inside a longer one is the longer one's ("Sam K." isn't Sam).
export function mentionedIn<T extends NamedFriend>(text: string, friends: T[]): T[] {
  return mentionedAt(text, friends).map((found) => found.friend);
}

// The same friends, each with where its name first stands as a whole name in the words, so they can be put in the
// order they were written.
export function mentionedAt<T extends NamedFriend>(text: string, friends: T[]): { friend: T; at: number }[] {
  const spans = friends.map((friend) => {
    const name = plainName(friend.shortName);
    if (name === "") return [];
    return [...text.matchAll(new RegExp(edged(name), "giu"))].map((m) => ({ from: m.index, to: m.index + m[0].length }));
  });
  const inside = (span: { from: number; to: number }) =>
    spans.flat().some((other) => other.from <= span.from && other.to >= span.to && other.to - other.from > span.to - span.from);
  return friends.flatMap((friend, i) => {
    const whole = (spans[i] ?? []).filter((span) => !inside(span));
    return whole.length === 0 ? [] : [{ friend, at: Math.min(...whole.map((span) => span.from)) }];
  });
}

// Your friends without those the words don't mean, once you picked some with @ (spec 010, "Friends you picked with @"): the
// first name of a friend you picked is theirs, so another with that name stays only when the words have a name of their
// own ("Sam Lee", "Sam L"), or the first name beside the picked friend's longer one ("Sam L. and Sam").
export function besidePicks<T extends NamedFriend & { fullName?: string }>(text: string, friends: T[], picked: string[]): T[] {
  const first = (friend: NamedFriend) => plain(friend.shortName).split(" ")[0] ?? "";
  const picks = friends.filter((f) => picked.includes(f.id));
  const firsts = picks.map(first);
  const others = friends.filter((f) => !picked.includes(f.id) && firsts.includes(first(f)));
  if (others.length === 0) return friends;
  const names = [...picks, ...others].flatMap(({ id, shortName, fullName = "" }) =>
    [shortName, fullName].map((name) => ({ id, shortName: plainName(name).replace(/\.$/u, "") })));
  // "Text Sam a photo" isn't Sam A., nor "tell sam i'm late" Sam I.
  const found = mentionedAt(text.replace(/ (?:a(?= )|[Ii](?=[ '’]))(?=.[\p{L}\p{N}])/gu, " "), names);
  const theirs = found.filter(({ friend }) => picked.includes(friend.id)).map(({ friend }) => plain(friend.shortName));
  const named = found.filter(({ friend }) => {
    const name = plain(friend.shortName);
    return !theirs.includes(name) && (!firsts.includes(name) || theirs.some((longer) => longer.startsWith(`${name} `)));
  });
  return friends.filter((f) => !others.includes(f) || named.some(({ friend }) => friend.id === f.id));
}

// The most friends sent with a chat message, and how many go when there are more (spec 010, "The AI calls").
const ALL_UP_TO = 50;
const CLOSEST = 20;

// The friends sent with a chat message, for the model to pick from: all of them up to 50; past that, the 20 whose
// names are closest to a word in the message (fewest letters to change, for its length; a name with no capitals,
// as in Chinese, anywhere in it, as mentionedIn finds them), plus `keep` (the friends on the chat's open cards and the
// one the message is about). In the order of your friends.
export function shortlist<T extends NamedFriend>(text: string, friends: T[], keep: string[]): T[] {
  if (friends.length <= ALL_UP_TO) return friends;
  const words = text.toLowerCase().split(/[^\p{L}\p{N}]+/u).filter((w) => w !== "");
  const caseless = (name: string) => /\p{L}/u.test(name) && !/[\p{Lu}\p{Ll}]/u.test(name);
  const away = (friend: T): number => {
    const names = plain(friend.shortName).split(" ");
    if (names.some((n) => caseless(n) && text.includes(n))) return 0;
    const gaps = words.flatMap((w) => names.map((n) => edits(w, n) / Math.max(Array.from(w).length, Array.from(n).length)));
    return Math.min(1, ...gaps);
  };
  const ranked = friends.map((friend, i) => ({ friend, i, away: away(friend) })).sort((x, y) => x.away - y.away || x.i - y.i);
  const picked = new Set(ranked.slice(0, CLOSEST).map((r) => r.friend.id));
  return friends.filter((f) => picked.has(f.id) || keep.includes(f.id));
}
