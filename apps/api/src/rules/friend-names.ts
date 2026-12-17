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

// How far a name is from a friend's: 0 for the same name, 1 for the start of it ("Pri" for Priya), otherwise the edits
// to their short name or its first word ("Sam" for "Sam K."); null when it's too far to be a slip. Short names allow
// fewer slips: from 4 letters on, 2 ("June" for Jeun); at 3, one letter added or missing ("Jon" for John) but never
// changed ("Ben" isn't Ken); under 3, none.
function distance(said: string, friend: string): number | null {
  const name = plain(friend);
  const first = name.split(" ")[0] ?? name;
  if (said === name || said === first) return 0;
  const letters = Array.from(said).length;
  if (letters < 3) return null;
  if (first.startsWith(said)) return 1;
  const found = Math.min(edits(said, name), edits(said, first));
  if (letters > 3) return found <= 2 ? found : null;
  return found === 1 && Array.from(first).length !== letters ? found : null;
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
// "Go to the gym with Jeun", so the card and the saved promise spell your friend's name the way you saved it.
export function spelledAs(text: string, said: string, friend: NamedFriend): string {
  const name = said.trim();
  if (name === "" || plain(name) === plain(friend.shortName)) return text;
  const escaped = name.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return text.replace(new RegExp(`(?<![\\p{L}\\p{N}])${escaped}(?![\\p{L}\\p{N}])`, "giu"), friend.shortName);
}
