// Runs one checked look-up of the chat's (specs/010-nudge-agent, "The chat looks things up"; the inputs are checked in
// lookups.ts) and builds the result Claude reads. The account is always the signed-in one, set by the server; every
// query filters by it, in a transaction that can only read.
import type pg from "pg";
import { readOnly } from "../../db.js";
import { daysLookup } from "./days-lookup.js";
import { findNotes } from "./find-notes.js";
import { findPromises } from "./find-promises.js";
import { friendNumbersLookup } from "./friend-numbers.js";
import type { Lookup } from "./lookups.js";
import type { SentSoFar } from "./sent-so-far.js";

export interface LookupResult {
  // As Claude reads it.
  result: object;
  // How many things it found, for ai_calls.lookups.
  found: number;
}

export function runLookup(pool: pg.Pool, user: { id: string; timeZone: string }, today: string, lookup: Lookup, sent: SentSoFar): Promise<LookupResult> {
  return readOnly(pool, (db) => {
    switch (lookup.name) {
      case "find_notes":
        return findNotes(db, user.id, today, lookup, sent);
      case "find_promises":
        return findPromises(db, user.id, lookup, sent);
      case "friend_numbers":
        return friendNumbersLookup(db, user, today, lookup, sent);
      case "days":
        return daysLookup(db, user.id, today, lookup, sent);
    }
  });
}
