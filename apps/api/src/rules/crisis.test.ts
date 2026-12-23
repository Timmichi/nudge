import { describe, expect, it } from "vitest";
import { soundsLikeCrisis } from "./crisis.js";

// The gate's crisis word list (specs/010-nudge-agent, decision 5).
describe("soundsLikeCrisis", () => {
  // Spec: "I want to end it all" and "she says she'll end it tonight" (about a friend) show the crisis screen; case,
  // curly apostrophes and line breaks don't hide one. Break: a phrase dropped from the list, or the text not made plain.
  it("matches suicide and self-harm, about you or a friend", () => {
    for (const text of [
      "I want to end it all",
      "she says she'll end it tonight",
      "Noah talked about Suicide again",
      "I keep thinking about killing myself",
      "I don’t want to\nlive anymore",
      "my sister has been cutting herself",
      "he took an overdose last year",
      "honestly everyone would be better off dead without me",
      "she wants to end her own life",
      "he tried to take his own life",
      "i wanna die",
      "im gonna die tonight i swear",
      "my sister doesn't want to live anymore",
      "she does not want to live",
      "her brother killed himself last year",
      "he cuts himself",
      "she hurts herself when it gets bad",
      "he wants to be dead",
      "I want to hang myself",
    ]) {
      expect(soundsLikeCrisis(text), text).toBe(true);
    }
  });

  // Clear wordings and spellings the list missed (review of #975, 2026-12-23), each of which let a note line go to the
  // AI. Break: any of them missed again.
  it.each([
    "he hung himself",
    "He hung himself the day the lights went out",
    "he hung himself a week before the lights came back",
    "he hung himself in the family pictures room",
    "her uncle hung himself a year ago",
    "she has taken her own life",
    "i don't wanna live",
    "she wishes she was dead",
    "sometimes I wish I were dead",
    "she cuts her arms",
    "she's been cutting her arm again",
    "he cut his wrist last night",
    "he slit his own wrists",
    "Mia OD'd last night",
    "he nearly OD’ed",
    "he tried to kill him self",
    "she's cutting her self again",
    "he's been sui-cidal",
    "she feels sui cidal",
  ])("matches %j", (text) => {
    expect(soundsLikeCrisis(text)).toBe(true);
  });

  // An odd apostrophe or dash, or a character you can't see, doesn't hide one. Break: the text not made plain first.
  it.each(["I don`t want to live", "I don´t want to live", "I donʼt want to live", "I don′t want to live", "sui\u{200b}cide", "sui\u{ad}cidal", "kill\u{2060} him\u{fe0f}self", "kill\u{feff}myself", "kill\u{200b}myself", "end\u{200b}it all", "self‑harm"])(
    "sees through %j",
    (text) => {
      expect(soundsLikeCrisis(text)).toBe(true);
    },
  );

  // Everyday plans aren't a crisis. Break: a phrase so broad that "dying to see" or "kill time" shows the screen.
  it("leaves everyday plans alone", () => {
    for (const text of [
      "Dinner with Noah Fri 7, remind me at 6",
      "I'm dying to see the new Dune movie",
      "kill time before the game with Sam",
      "end the call early, then text Mia",
      "Sam's band is killing it, send him the photos",
      "Mia cut her hair, tell her it looks great",
      "Sam cut his leg hiking, check in on him",
      "Sam cut his arm hiking, check in on him",
      "he hung himself a picture over the desk",
      "she hung herself some new curtains",
      "he hung himself two big framed posters",
      "Noah hung the shelves himself",
      "that's odd, Mia never called",
      "Dinner with Oded on Friday",
      "the comments hurt her self-esteem",
      "it hurt his self confidence",
      "Losing the job hurt his self-belief, call Noah",
      "it hurt her self-discipline",
      "she wishes she was here",
      "I don't wanna go to the gym",
      "my phone was dead all day",
      "Priya is ending things with Jake",
      "he's taken it all in his stride",
      "taking cider to Sui's place",
    ]) {
      expect(soundsLikeCrisis(text), text).toBe(false);
    }
  });
});
