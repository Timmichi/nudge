// Which of your friends a name in a message to Nudge means (specs/010-nudge-agent, "The AI calls"). The model copies
// names as you wrote them and this code decides, so the same name always finds the same friend. Tim, 2026-12-16: he
// typed "June" for his friend Jeun and got a card for a stranger.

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

const plain = (name: string): string => name.trim().toLowerCase();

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
// "Go to the gym with Jeun", so the card and the saved promise spell your friend's name the way you saved it. Only the
// first time it's written: "June" later in the words may be the month (from /code-review).
export function spelledAs(text: string, said: string, friend: NamedFriend): string {
  const name = said.trim();
  if (name === "" || plain(name) === plain(friend.shortName)) return text;
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  // A function, so a "$" in the saved name is kept as written.
  return text.replace(new RegExp(`(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`, "iu"), () => friend.shortName);
}

// The friends whose saved name is in the words as a whole name ("Send Jeun a photo", "Noah's", "Sam K."), in the order
// of your friends. A name two friends share is in neither's ("Sam" for Sam K. and Sam L.), so no one is picked for you.
// `asAName`: written as a name, with a capital letter, so a friend saved as "Mom" isn't in "Priya's mom" (for the words
// Nudge writes; your own message may be all lower case).
export function namedIn<T extends NamedFriend>(text: string, friends: T[], asAName = false): T[] {
  const shared = (friend: T): boolean => friends.filter((f) => plain(f.shortName) === plain(friend.shortName)).length > 1;
  return friends.filter((friend) => {
    if (shared(friend)) return false;
    const name = friend.shortName.trim().replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
    if (name === "") return false;
    const found = new RegExp(`(?<![\\p{L}\\p{N}])${name}(?![\\p{L}\\p{N}])`, "giu");
    return [...text.matchAll(found)].some((m) => !asAName || /^\p{Lu}/u.test(m[0]));
  });
}
