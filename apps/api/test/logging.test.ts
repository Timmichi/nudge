import { Writable } from "node:stream";
import { describe, expect, it } from "vitest";
import { buildApp, logRedaction, logSerializers } from "../src/app.js";
import { memoryUsers } from "./support/memory-users.js";
import { unusedFriends } from "./support/unused-friends.js";
import { unusedBubbles } from "./support/unused-bubbles.js";
import { unusedNotes } from "./support/unused-notes.js";
import { unusedReminders } from "./support/unused-reminders.js";
import { unusedCheckIns } from "./support/unused-check-ins.js";

describe("logs", () => {
  // What the server logs for one request, with a sign-in token.
  const logged = async (url: string): Promise<string> => {
    const lines: string[] = [];
    const stream = new Writable({
      write(chunk: Buffer, _encoding, done) {
        lines.push(chunk.toString());
        done();
      },
    });
    const app = buildApp(
      { auth: { supabaseUrl: "https://example.supabase.co", keys: () => Promise.reject(new Error("unused")), allowTestUsers: false }, users: memoryUsers(), friends: unusedFriends, bubbles: unusedBubbles, notes: unusedNotes, reminders: unusedReminders, checkIns: unusedCheckIns, now: () => new Date(), deletion: null, ready: () => Promise.resolve([]), commit: "unknown", stagingRoutes: false },
      { logger: { level: "info", redact: logRedaction, serializers: logSerializers, stream } },
    );
    // A later feature that logs headers by mistake must still not leak the token.
    app.addHook("onRequest", (request, _reply, done) => {
      request.log.info({ headers: request.headers }, "incoming");
      done();
    });
    await app.inject({ method: "GET", url, headers: { authorization: "Bearer secret-token-123" } });
    await app.close();
    return lines.join("");
  };

  it("never contain a sign-in token, even when a log line includes the request headers", async () => {
    const output = await logged("/health");
    expect(output).toContain("incoming");
    expect(output).toContain("[redacted]");
    expect(output).not.toContain("secret-token-123");
  });

  // Spec 015, "Searching notes": the server's own log leaves out what you typed. Break: Fastify's own request line, which
  // holds the whole address.
  it("never contain what you searched for in Notes", async () => {
    const output = await logged("/v1/notes/search?q=Noah%20surgery&friendId=1");
    expect(output).toContain('"url":"/v1/notes/search"');
    expect(output).not.toContain("surgery");
  });
});
