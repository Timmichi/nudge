// How the chat counts promises (specs/010-nudge-agent/tools.md, find_promises). Pure.
import type { MemberState } from "./promises.js";

export type Outcome = "open" | "kept" | "called_off" | "broken" | "they_cancelled";
const outcomes: Record<MemberState, Outcome> = {
  open: "open",
  done: "kept",
  cancelled: "called_off",
  missed: "broken",
  expired: "broken",
  friend_cancelled: "they_cancelled",
  // Only a nudge is skipped; a promise never is.
  skipped: "called_off",
};
export const outcomeOf = (state: MemberState): Outcome => outcomes[state];

export interface PromiseCounts {
  made: number;
  kept: number;
  calledOff: number;
  broken: number;
  theyCancelled: number;
  open: number;
}
export function countOutcomes(all: Outcome[]): PromiseCounts {
  const of = (outcome: Outcome) => all.filter((o) => o === outcome).length;
  return { made: all.length, kept: of("kept"), calledOff: of("called_off"), broken: of("broken"), theyCancelled: of("they_cancelled"), open: of("open") };
}
