// The hand-written nudges (specs/006-nudges "The nightly job and the AI"): what a rhythm nudge says when the AI can't
// help (the cap reached, Anthropic down, a refusal, a bad answer), so a rhythm nudge always comes. Verb first, under
// 40 characters, no names (the chip already shows who). Each kind's words follow the pick order in
// nudge-rebuild-spec ("Counts as"): a thing changes hands is Give, a job for them is Help, and so on.
import type { CountsAs } from "./stars.js";

export const fallbacks: Record<CountsAs, readonly string[]> = {
  text: [
    "Send them a photo from your day",
    "Text them a song you've had on repeat",
    "Ask how their week is going",
    "Send a quick thinking-of-you",
  ],
  call: ["Call just to hear how they are", "Ring them on your walk home", "Call and catch up on the news"],
  think_of_them: [
    "Think of one thing you love about them",
    "Remember a favourite day together",
    "Wish them a good week, quietly",
  ],
  play: ["Play a quick online game together", "Watch the same show and swap takes", "Start a word game with them"],
  give: ["Mail them a handwritten card", "Lend them a book you loved", "Send them a little treat"],
  help: ["Run an errand for them", "Help with a job they've put off", "Lend a hand with something they need"],
  meet_up: ["Grab a coffee together", "Go for a walk together", "Share a meal this week"],
};

// The list in turn, one kind after another, so the kinds take turns.
const inTurn: { text: string; countsAs: CountsAs }[] = (() => {
  const kinds = Object.keys(fallbacks) as CountsAs[];
  const longest = Math.max(...kinds.map((k) => fallbacks[k].length));
  const all: { text: string; countsAs: CountsAs }[] = [];
  for (let i = 0; i < longest; i += 1) {
    for (const countsAs of kinds) {
      const text = fallbacks[countsAs][i];
      if (text !== undefined) all.push({ text, countsAs });
    }
  }
  return all;
})();

// The next hand-written nudge for a friend, from their last 10 bubbles (`recent`, newest first): the one after the
// last of the list among them, passing over any among them, so the whole list comes round in turn. The list is longer
// than 10, so one is always free. `tonight` holds the list's nudges already given to other friends tonight, newest
// first: they count as newer still, and are passed over too while another is free.
export function fallbackFor(recent: string[], tonight: string[] = []): { text: string; countsAs: CountsAs } {
  const last10 = recent.slice(0, 10);
  const newest = [...tonight, ...last10];
  const lastUsed = newest.map((text) => inTurn.findIndex((f) => f.text === text)).find((i) => i >= 0) ?? -1;
  const order = [...inTurn.slice(lastUsed + 1), ...inTurn.slice(0, lastUsed + 1)];
  const free = order.filter((f) => !last10.includes(f.text));
  const next = free.find((f) => !tonight.includes(f.text)) ?? free[0];
  if (next === undefined) throw new Error("The hand-written list must be longer than 10.");
  return next;
}
