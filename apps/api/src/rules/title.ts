// A bubble's title (PR #127, specs/004-today): 1 to 40 characters as a person counts them, so an emoji or an accented
// letter is one. Postgres counts code points, so its check allows up to 160 and the API holds both limits: what the
// API accepts the database always saves.
export const TITLE_MAX = 40;
export const TITLE_MAX_CODE_POINTS = 160;

const graphemes = new Intl.Segmenter("en", { granularity: "grapheme" });

// How many characters a person would count.
export const titleLength = (title: string): number => [...graphemes.segment(title)].length;

export function titleFits(title: string): boolean {
  const length = titleLength(title);
  return length >= 1 && length <= TITLE_MAX && Array.from(title).length <= TITLE_MAX_CODE_POINTS;
}
