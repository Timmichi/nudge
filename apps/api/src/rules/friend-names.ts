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

// A name for matching: plain (plainName), in lower case.
const plain = (name: string): string => plainName(name).toLowerCase();

const sorted = (word: string): string => Array.from(word).sort().join("");

// The slips allowed between what you wrote and a name, by the shorter of the two: from 6 letters, 2; from 4, 1
// ("Priyah" for Priya), or 2 when it's the same letters in another order, starting the same ("June" for Jeun, Tim's
// case); at 3, only a letter you left out ("Jon" for John), never one changed or added ("Ben" isn't Ken, "Dana" isn't
// Ana); under 3, none. Two letters off a short name is often someone else (Kevin isn't Ken, Lily isn't Lisa, Isla isn't
// Lisa; from /code-review).
function slipsFrom(said: string, word: string): number | null {
  const found = edits(said, word);
  const shorter = Math.min(Array.from(said).length, Array.from(word).length);
  if (shorter >= 6) return found <= 2 ? found : null;
  const reordered = found === 2 && said[0] === word[0] && sorted(said) === sorted(word);
  if (shorter >= 4) return found <= 1 || reordered ? found : null;
  if (shorter === 3) return found === 1 && Array.from(said).length < Array.from(word).length ? found : null;
  return null;
}

// How far a name is from a friend's, closest first: 0 for their whole name, 0.1 for their first name ("Sam" for "Sam
// K.", so a friend saved as just "Sam" wins over "Sam K."; from /code-review), 0.5 for the start of it ("Pri" for
// Priya), otherwise the slips to either (slipsFrom); null when it's too far to be a slip.
function distance(said: string, friend: string): number | null {
  const name = plain(friend);
  const first = name.split(" ")[0] ?? name;
  if (said === name) return 0;
  if (said === first) return 0.1;
  if (Array.from(said).length >= 3 && first.startsWith(said)) return 0.5;
  const found = [slipsFrom(said, name), slipsFrom(said, first)].filter((n) => n !== null);
  return found.length === 0 ? null : Math.min(...found);
}

// The friend a name means: the one friend with that name, or else the one friend closest to it. Two friends with the
// name ("Sam" with two Sams), two equally close, or nobody close: null, and Nudge asks who it is. The card shows the
// friend's own name before anything is saved.
export function friendFor(name: string, friends: NamedFriend[]): NamedFriend | null {
  const said = plain(name);
  if (said === "") return null;
  const scored = friends
    .map((friend) => ({ friend, away: distance(said, friend.shortName) }))
    .filter((s): s is { friend: NamedFriend; away: number } => s.away !== null);
  const best = Math.min(...scored.map((s) => s.away));
  const closest = scored.filter((s) => s.away === best);
  return closest.length === 1 ? (closest[0]?.friend ?? null) : null;
}

// The words with a name you wrote swapped for the friend it found, whole words only: "Go to the gym with June" becomes
// "Go to the gym with Jeun", so the card and the saved promise spell your friend's name the way you saved it, as a plain
// name ("Rachel", for "Rachel ❤️"). Only the first time it's written: "June" later in the words may be the month (from
// /code-review).
export function spelledAs(text: string, said: string, friend: NamedFriend): string {
  const name = said.trim();
  // The same name in another case stays as written; with the friend's emoji ("Rachel ❤️") it's swapped for the plain
  // name (from /code-review).
  if (name === "" || (plainName(name) === name && plain(name) === plain(friend.shortName))) return text;
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  // A function, so a "$" in the saved name is kept as written.
  return text.replace(new RegExp(`(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`, "iu"), () => plainName(friend.shortName));
}

// The friends whose saved name, as a plain name, is in the words as a whole name ("Send Jeun a photo", "Noah's", "Sam
// K.", "Rachel" for "Rachel ❤️"), in the order of your friends, names two friends share included. A name inside a
// longer one is the longer one's ("Sam K." isn't Sam). `asAName`: written as a name, with a capital letter, so a
// friend saved as "Mom" isn't in "Priya's mom" (for the words Nudge writes; your own message may be all lower case).
// A name with no capitals ("李明"), or saved without one ("jeun"), counts as written; one with no capitals is found
// inside other letters too, as Chinese, Japanese and Thai have no spaces between words ("给李明打电话").
export function mentionedIn<T extends NamedFriend>(text: string, friends: T[], asAName = false): T[] {
  const asWritten = (found: string, saved: string): boolean => {
    const first = (word: string) => word.charAt(0);
    const caseless = (letter: string) => letter.toLowerCase() === letter.toUpperCase();
    return /^\p{Lu}/u.test(found) || caseless(first(found)) || !/^\p{Lu}/u.test(saved);
  };
  const spans = friends.map((friend) => {
    const name = plainName(friend.shortName).replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    if (name === "") return [];
    const edge = /\p{L}/u.test(name) && !/[\p{Lu}\p{Ll}]/u.test(name) ? "" : "[\\p{L}\\p{N}]";
    const found = new RegExp(edge === "" ? name : `(?<!${edge})${name}(?!${edge})`, "giu");
    return [...text.matchAll(found)]
      .filter((m) => !asAName || asWritten(m[0], plainName(friend.shortName)))
      .map((m) => ({ from: m.index, to: m.index + m[0].length }));
  });
  const inside = (span: { from: number; to: number }) =>
    spans.flat().some((other) => other.from <= span.from && other.to >= span.to && other.to - other.from > span.to - span.from);
  return friends.filter((_, i) => (spans[i] ?? []).some((span) => !inside(span)));
}

// The friends named in the words (mentionedIn), but no one by a name two friends share ("Sam" for two Sams), so no one
// is picked for you.
export function namedIn<T extends NamedFriend>(text: string, friends: T[], asAName = false): T[] {
  const shared = (friend: T): boolean => friends.filter((f) => plain(f.shortName) === plain(friend.shortName)).length > 1;
  return mentionedIn(text, friends, asAName).filter((friend) => !shared(friend));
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
