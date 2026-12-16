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

  // Everyday plans aren't a crisis. Break: a phrase so broad that "dying to see" or "kill time" shows the screen.
  it("leaves everyday plans alone", () => {
    for (const text of [
      "Dinner with Noah Fri 7, remind me at 6",
      "I'm dying to see the new Dune movie",
      "kill time before the game with Sam",
      "end the call early, then text Mia",
      "Sam's band is killing it, send him the photos",
    ]) {
      expect(soundsLikeCrisis(text), text).toBe(false);
    }
  });
});
