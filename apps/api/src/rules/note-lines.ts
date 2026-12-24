// A note page's lines as the server keeps them (specs/015-notes, "What you can do", item 8; Tim, 2026-12-21): code,
// never the AI, splits pasted text at its line breaks, and a line over 2,000 characters at its last sentence end
// before 2,000. Nudge never splits a shorter line by itself, however long the paragraph.

// The most characters a line holds, as a person counts them.
export const LINE_MAX = 2_000;

// A sentence ends at ".", "!" or "?" followed by a space or a line's end.
const SENTENCE_END = /[.!?]["')\]]*(?=\s|$)/gu;

// One line as sent, cut where it must be: at each line break, then any piece over 2,000 characters at its last
// sentence end before 2,000 (or at 2,000 with none). Blank pieces go; spaces around a cut go with it. In order.
export function linePieces(text: string): string[] {
  return text
    .split(/\r\n|\r|\n|\u2028|\u2029/u)
    .flatMap(fitted)
    .filter((piece) => piece.trim() !== "");
}

function fitted(text: string): string[] {
  const letters = Array.from(text);
  if (letters.length <= LINE_MAX) return [text];
  const head = letters.slice(0, LINE_MAX).join("");
  // Sentence ends found in the whole text, so a "." at the 2,000th character is an end only if a space follows it.
  const ends = [...text.matchAll(SENTENCE_END)].map((m) => m.index + m[0].length).filter((end) => end <= head.length);
  const cut = ends.at(-1) ?? head.length;
  return [text.slice(0, cut).trimEnd(), ...fitted(text.slice(cut).trimStart())];
}

// Which of `added`, the new lines of one save, are pieces of the line `was`, cut in that save to `now` ("" when it's gone):
// those with a whole sentence it lost, or the rest of it, on one of them or across several. Sharing a few words isn't
// enough, so "Priya" typed below a line about her is no piece of it.
export function piecesCut(was: string, now: string, added: readonly { id: string; text: string }[]): Set<string> {
  const [old, kept] = [wordsOf(was), wordsOf(now)];
  const lines = added.map((l) => ({ id: l.id, words: wordsOf(l.text) })).filter((l) => l.words !== " ");
  const lost = sentencesLost(was, kept);
  const holding = new Set(lines.filter((l) => lost.some((sentence) => has(l.words, sentence))).map((l) => l.id));
  let rest = old.startsWith(kept) ? old.slice(kept.length - 1) : " ";
  const pieces: string[] = [];
  for (const line of lines) {
    if (has(line.words, rest)) return new Set([...holding, ...pieces, line.id]);
    if (!rest.startsWith(line.words)) continue;
    pieces.push(line.id);
    rest = rest.slice(line.words.length - 1);
  }
  return holding;
}

// Whether a line that read `before` and now `after` took in words the line `was` lost in the same save (`now`, "" when it's
// gone): a whole sentence, its beginning or its end, however short, but not reworded nor a few words from its middle.
export function tookIn(was: string, now: string, before: string, after: string): boolean {
  const [old, kept, had, has] = [wordsOf(was), wordsOf(now), wordsOf(before), wordsOf(after)];
  const lost = sentencesLost(was, kept);
  if (old.startsWith(kept)) lost.push(old.slice(kept.length - 1));
  if (old.endsWith(kept)) lost.push(old.slice(0, old.length - kept.length + 1));
  return lost.some((words) => has.includes(words) && !had.includes(words));
}

// The sentences of `was` that aren't in the words kept of it.
const sentencesLost = (was: string, kept: string): string[] => was.replace(SENTENCE_END, "$&\n").split("\n").map(wordsOf).filter((sentence) => !kept.includes(sentence));

// One word has to be the whole line: "tea" cut from a line isn't in "Bought tea for Leo".
const has = (line: string, part: string): boolean => line === part || (part.trim().includes(" ") && line.includes(part));

// A text's words with a space around each, so one text is found in another only at whole words: " priya hates tea ".
const wordsOf = (text: string): string => [" ", ...(text.toLowerCase().match(/[\p{L}\p{M}\p{N}'’]+/gu) ?? []).map((word) => `${word} `)].join("");
