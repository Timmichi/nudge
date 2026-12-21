// Answers from a real run, saved for the app's own card code: apps/ios/Tests/AgentAnswerTests.swift sends each case's
// messages through the chat with these answers and checks what the phone shows (who each card is for, Counts as, and
// that a change stays one card), at no cost a run. `--keep-answers` writes them; tuning cases only, as the held-out
// words stay out of this public repo.
import { writeFileSync } from "node:fs";
import { join } from "node:path";
import { apiDir } from "./harness.js";

export interface SavedMessage {
  text: string;
  // The server's body, as the app got it.
  answer: unknown;
  // The refs of the open cards this message went with, in order (the app gives its own; the test maps them).
  refs: string[];
}

export interface SavedCase {
  id: string;
  // The account's Nudge day, which the answer's days are counted from.
  today: string;
  // Friend id to saved name.
  friends: Record<string, string>;
  // A follow-up that changes the first message's card, so the chat must still show as many cards as before.
  change: boolean;
  messages: SavedMessage[];
}

const answersFile = join(apiDir, "../ios/Tests/AgentAnswers.json");

// Only cases with a card or an idea to show.
export function keepAnswers(saved: SavedCase[]): string {
  const shown = saved.filter((c) =>
    c.messages.some((m) => {
      const kind = (m.answer as { answer?: { kind?: string } }).answer?.kind;
      return kind === "cards" || kind === "ideas";
    }),
  );
  writeFileSync(answersFile, `${JSON.stringify(shown.sort((a, b) => a.id.localeCompare(b.id)), null, 2)}\n`);
  return answersFile;
}
