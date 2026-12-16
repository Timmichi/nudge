import { Writable } from "node:stream";
import { describe, expect, it } from "vitest";
import { buildApp, logRedaction } from "../src/app.js";
import { memoryUsers } from "./support/memory-users.js";
import { unusedFriends } from "./support/unused-friends.js";
import { unusedBubbles } from "./support/unused-bubbles.js";
import { unusedNotes } from "./support/unused-notes.js";
import { unusedReminders } from "./support/unused-reminders.js";
import { unusedCheckIns } from "./support/unused-check-ins.js";

describe("logs", () => {
  it("never contain a sign-in token, even when a log line includes the request headers", async () => {
    const lines: string[] = [];
    const stream = new Writable({
      write(chunk: Buffer, _encoding, done) {
        lines.push(chunk.toString());
        done();
      },
    });
    const app = buildApp(
      { auth: { supabaseUrl: "https://example.supabase.co", keys: () => Promise.reject(new Error("unused")), allowTestUsers: false }, users: memoryUsers(), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null, ready: () => Promise.resolve([]), commit: "unknown", stagingRoutes: false },
      { logger: { level: "info", redact: logRedaction, stream } },
    );
    // A later feature that logs headers by mistake must still not leak the token.
    app.addHook("onRequest", (request, _reply, done) => {
      request.log.info({ headers: request.headers }, "incoming");
      done();
    });
    await app.inject({ method: "GET", url: "/health", headers: { authorization: "Bearer secret-token-123" } });
    await app.close();

    const output = lines.join("");
    expect(output).toContain("incoming");
    expect(output).toContain("[redacted]");
    expect(output).not.toContain("secret-token-123");
  });
});
