// Stars by what a bubble counts as (spec F7), doubled on 2026-12-07 so the Kept your word bonus (half) is always
// whole. The limits (once per friend a day, 800 a week) come with F7; the bonus is src/rules/promises.ts.
export const countsAsKinds = ["text", "call", "think_of_them", "play", "give", "help", "meet_up"] as const;
export type CountsAs = (typeof countsAsKinds)[number];

const starsByKind: Record<CountsAs, number> = {
  text: 10,
  call: 40,
  think_of_them: 20,
  play: 40,
  give: 40,
  help: 80,
  meet_up: 80,
};

// A promise to yourself is a flat 10, whatever it counts as (Q39); its 30-a-day cap comes with F7.
export const STARS_FOR_YOURSELF = 10;

export const starsFor = (countsAs: CountsAs, forYourself = false): number =>
  forYourself ? STARS_FOR_YOURSELF : starsByKind[countsAs];
