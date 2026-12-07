// Stars by what a bubble counts as (spec F7). The limits (once per friend a day, 400 a week) and the Kept your word
// bonus come with F4 and F7; this is only the kind's own amount.
export const countsAsKinds = ["text", "call", "think_of_them", "play", "give", "help", "meet_up"] as const;
export type CountsAs = (typeof countsAsKinds)[number];

const starsByKind: Record<CountsAs, number> = {
  text: 5,
  call: 20,
  think_of_them: 10,
  play: 20,
  give: 20,
  help: 40,
  meet_up: 40,
};

// A promise to yourself is a flat 5, whatever it counts as (Q39); its 15-a-day cap and Kept your word come with F7.
export const STARS_FOR_YOURSELF = 5;

export const starsFor = (countsAs: CountsAs, forYourself = false): number =>
  forYourself ? STARS_FOR_YOURSELF : starsByKind[countsAs];
