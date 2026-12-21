import { generateKeyPairSync } from "node:crypto";
import { createServer, type Http2Server, type IncomingHttpHeaders } from "node:http2";
import type { AddressInfo } from "node:net";
import { importSPKI, jwtVerify } from "jose";
import { afterAll, beforeAll, describe, expect, it } from "vitest";
import { apns, apnsKeyFrom, type Apns } from "../src/modules/reminders/apns.js";

// The APNs client (specs/012-reminders, plan.md "APNs") against a local HTTP/2 server standing in for Apple's.
const pair = generateKeyPairSync("ec", { namedCurve: "P-256" });
const privateKey = pair.privateKey.export({ type: "pkcs8", format: "pem" }).toString();
const publicKey = pair.publicKey.export({ type: "spki", format: "pem" }).toString();
const key = { teamId: "TEAM123456", keyId: "KEY1234567", privateKey, topic: "so.trynudge.app.staging" };
const token = "ab".repeat(32);
const note = { title: "Sam · Bring the book", body: "The blue one", open: "tray" as const };
const stalled = "99".repeat(32);

// What Apple's stand-in answers, by token: the status and body to send back.
const answers = new Map<string, { status: number; body: string }>();
const seen: { headers: IncomingHttpHeaders; body: string }[] = [];
let server: Http2Server;
let host: string;
let now = new Date("2026-12-14T15:00:00Z");
let client: Apns;

beforeAll(async () => {
  server = createServer((request, response) => {
    let body = "";
    request.setEncoding("utf8");
    request.on("data", (chunk: string) => (body += chunk));
    request.on("end", () => {
      seen.push({ headers: request.headers, body });
      // Apple stalled: no answer at all.
      if (String(request.headers[":path"]).endsWith(stalled)) return;
      const answer = answers.get(String(request.headers[":path"]).replace("/3/device/", "")) ?? { status: 200, body: "" };
      response.writeHead(answer.status);
      response.end(answer.body);
    });
  });
  await new Promise<void>((resolve) => server.listen(0, "127.0.0.1", resolve));
  host = `http://127.0.0.1:${String((server.address() as AddressInfo).port)}`;
  client = apns(key, () => now, { sandbox: host, production: host });
});

afterAll(async () => {
  client.close();
  await new Promise((resolve) => server.close(resolve));
});

describe("apns", () => {
  // Apple's rules for a request: the device path, the app as topic, an alert, and a bearer token signed ES256 by the
  // key with its id and the Team ID. The collapse-id is the ping's, so a resend replaces the first (plan.md). Break:
  // any header missing or the token signed wrong, which Apple refuses (403).
  it("sends the note with a signed token and the collapse-id", async () => {
    seen.length = 0;
    expect(await client.send({ token, environment: "sandbox" }, note, "ping-1")).toEqual({ status: "sent" });
    const [request] = seen;
    expect(request?.headers).toMatchObject({
      ":method": "POST",
      ":path": `/3/device/${token}`,
      "apns-topic": "so.trynudge.app.staging",
      "apns-push-type": "alert",
      "apns-collapse-id": "ping-1",
    });
    expect(JSON.parse(request?.body ?? "")).toEqual({
      aps: { alert: { title: "Sam · Bring the book", body: "The blue one" }, sound: "default" },
      open: "tray",
    });
    const bearer = String(request?.headers.authorization).replace("bearer ", "");
    const verified = await jwtVerify(bearer, await importSPKI(publicKey, "ES256"), { issuer: "TEAM123456" });
    expect(verified.protectedHeader).toEqual({ alg: "ES256", kid: "KEY1234567" });
  });

  // Apple refuses a token made more often than every 20 minutes and one older than an hour. Break: a new token on
  // every send (Apple answers TooManyProviderTokenUpdates) or one kept for ever (ExpiredProviderToken).
  it("keeps its token for 30 minutes, then makes a new one", async () => {
    seen.length = 0;
    await client.send({ token, environment: "sandbox" }, note, "a");
    now = new Date(now.getTime() + 29 * 60_000);
    await client.send({ token, environment: "sandbox" }, note, "b");
    now = new Date(now.getTime() + 2 * 60_000);
    await client.send({ token, environment: "production" }, note, "c");
    const tokens = seen.map((r) => r.headers.authorization);
    expect([tokens[0] === tokens[1], tokens[1] === tokens[2]]).toEqual([true, false]);
  });

  // Plan.md: a token Apple calls gone (410) is deleted, as is one it calls bad; anything else is tried again later.
  // Break: a 410 read as failed (the dead phone is tried for ever) or a 500 read as gone (a good phone deleted).
  it("tells gone from failed", async () => {
    answers.set("cd".repeat(32), { status: 410, body: '{"reason":"Unregistered"}' });
    answers.set("ef".repeat(32), { status: 400, body: '{"reason":"BadDeviceToken"}' });
    answers.set("12".repeat(32), { status: 500, body: '{"reason":"InternalServerError"}' });
    const send = (t: string) => client.send({ token: t, environment: "production" }, note, "x");
    expect([await send("cd".repeat(32)), await send("ef".repeat(32)), await send("12".repeat(32))]).toEqual([
      { status: "gone" },
      { status: "gone" },
      { status: "failed", detail: "APNs answered 500 InternalServerError" },
    ]);
  });
});

describe("apns when things go wrong (from /code-review)", () => {
  // Apple stalls one request. Break: the wait running out without an answer (the stream only says "close"), so the run
  // never ends and every ping behind it waits.
  it("gives up on a request Apple doesn't answer", async () => {
    const quick = apns(key, () => now, { sandbox: host, production: host }, 200);
    const sent = await quick.send({ token: stalled, environment: "sandbox" }, note, "s");
    quick.close();
    expect(sent).toEqual({ status: "failed", detail: "APNs didn't answer in 0.2 seconds" });
  });

  // A key with the right first line and a broken body. Break: the signing outside the send's catch, so the run throws
  // instead of reporting a failed send.
  it("fails a send, not the run, with a key it can't read", async () => {
    const broken = apns({ ...key, privateKey: "-----BEGIN PRIVATE KEY-----\nAAAA\n-----END PRIVATE KEY-----" }, () => now, {
      sandbox: host,
      production: host,
    });
    const sent = await broken.send({ token, environment: "sandbox" }, note, "k");
    broken.close();
    expect(sent.status).toBe("failed");
  });

  // Apple refuses over 4 KB (413); details can be 2,000 characters, 1,500 emoji is 6 KB. Break: the body sent whole,
  // so that reminder never pings.
  it("cuts a long body to fit Apple's 4 KB", async () => {
    seen.length = 0;
    const long = { ...note, body: "🎉".repeat(1500) };
    expect(await client.send({ token, environment: "sandbox" }, long, "l")).toEqual({ status: "sent" });
    const sentBody = seen[0]?.body ?? "";
    const alert = (JSON.parse(sentBody) as { aps: { alert: { body: string } } }).aps.alert;
    expect([new TextEncoder().encode(sentBody).length <= 4096, alert.body.endsWith("🎉…")]).toEqual([true, true]);
  });

  // Apple measures the JSON text: a line break or a quote is 2 bytes there. 2,000 of them is 2,000 bytes as text but
  // 4,000 once sent. Break: cut by the text's own bytes, so the payload is over 4 KB and Apple answers 413.
  it("cuts by the size Apple measures, with line breaks and quotes", async () => {
    seen.length = 0;
    const quoted = { ...note, title: '"'.repeat(140), body: '"\n'.repeat(1000) };
    expect(await client.send({ token, environment: "sandbox" }, quoted, "q")).toEqual({ status: "sent" });
    const sentBody = seen[0]?.body ?? "";
    const alert = (JSON.parse(sentBody) as { aps: { alert: { body: string } } }).aps.alert;
    expect([new TextEncoder().encode(sentBody).length <= 4096, alert.body.endsWith("…")]).toEqual([true, true]);
  });
});

describe("apnsKeyFrom", () => {
  const env = { APPLE_TEAM_ID: "TEAM123456", APNS_KEY_ID: "KEY1234567", APPLE_CLIENT_ID: "so.trynudge.app", APNS_PRIVATE_KEY: privateKey };

  // Railway keeps the .p8 on one line with \n written out. Break: the escaped form read as is (jose can't import it).
  it("reads the key, with \\n written out too", () => {
    expect(apnsKeyFrom({ ...env, APNS_PRIVATE_KEY: privateKey.trim().replace(/\n/g, "\\n") })).toEqual({
      teamId: "TEAM123456",
      keyId: "KEY1234567",
      privateKey: privateKey.trim(),
      topic: "so.trynudge.app",
    });
  });

  // With a part missing (production has no APPLE_TEAM_ID yet), pings stay unsent. Break: a key made with an empty Team
  // ID, which Apple refuses on every send.
  it("is null with a part missing", () => {
    expect([apnsKeyFrom({ ...env, APPLE_TEAM_ID: "" }), apnsKeyFrom({ ...env, APNS_PRIVATE_KEY: "nope" })]).toEqual([null, null]);
  });
});
