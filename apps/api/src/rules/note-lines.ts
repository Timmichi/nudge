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
