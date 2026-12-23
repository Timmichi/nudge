// Notes' background job for one person, asked for after a save, a tag or an Allow: the reading call, then their lines'
// numbers for Notes search, so Nudge's own tags count (specs/015-notes, "Searching notes").
import { VoyageError } from "./voyage.js";

const HOUR = 60 * 60 * 1000;

interface Parts {
  // Each does one run for one person, and answers true when more of their lines wait.
  read: (userId: string) => Promise<boolean>;
  number: (userId: string) => Promise<boolean>;
  // For the server's log, and for Sentry. An error's message and stack only, never the lines.
  log: (details: object, message: string) => void;
  report: (message: string, reason: string) => void;
  now: () => number;
}

// Each step runs on its own, so one failing never stops the other. True when either has more to do. Voyage AI being down,
// or its key being wrong, fails everyone's numbers, so this server reports that once an hour at most; each is logged.
export function createLinesJob({ read, number, log, report, now }: Parts): (userId: string) => Promise<boolean> {
  let voyageReported = -Infinity;
  const more = async (what: string, userId: string, step: Parts["read"]): Promise<boolean> => {
    try {
      return await step(userId);
    } catch (error) {
      const reason = error instanceof Error ? `${error.name}: ${error.message}` : "unknown error";
      log({ userId, reason, stack: error instanceof Error ? error.stack : undefined }, `${what} failed`);
      if (error instanceof VoyageError) {
        if (now() - voyageReported < HOUR) return false;
        voyageReported = now();
      }
      report(`${what} failed`, `${reason} (account ${userId})`);
      return false;
    }
  };
  return async (userId) => {
    const toRead = await more("reading one person's note lines", userId, read);
    const toNumber = await more("getting the numbers for one person's note lines", userId, number);
    return toRead || toNumber;
  };
}
