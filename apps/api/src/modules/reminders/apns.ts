// Apple's push service (APNs), straight from the server (spec section 4; specs/012-reminders plan.md "APNs"): Node's own
// http2, and a short ES256 token signed with the APNs key (jose, already used for Sign in with Apple). No new package.
import { connect, type ClientHttp2Session } from "node:http2";
import { importPKCS8, SignJWT } from "jose";

export interface ApnsKey {
  // The 10-character Team ID (APPLE_TEAM_ID, shared with Sign in with Apple).
  teamId: string;
  // The APNs key's id (APNS_KEY_ID).
  keyId: string;
  // The .p8 file's text (APNS_PRIVATE_KEY).
  privateKey: string;
  // The app's bundle id for this server (APPLE_CLIENT_ID): APNs calls it the topic.
  topic: string;
}

// The key the server was given, if every part is there; null leaves pings unsent (logged once at start). A .p8 pasted
// on one line with \n in it works too, as for Sign in with Apple.
export function apnsKeyFrom(env: NodeJS.ProcessEnv): ApnsKey | null {
  const teamId = env.APPLE_TEAM_ID?.trim() ?? "";
  const keyId = env.APNS_KEY_ID?.trim() ?? "";
  const topic = env.APPLE_CLIENT_ID?.trim() ?? "";
  const privateKey = (env.APNS_PRIVATE_KEY ?? "").replace(/\\n/g, "\n").trim();
  if (teamId === "" || keyId === "" || topic === "" || !privateKey.includes("BEGIN PRIVATE KEY")) return null;
  return { teamId, keyId, privateKey, topic };
}

export type Environment = "sandbox" | "production";

// What a phone shows: a title and a body, and where a tap goes (the app reads `open`).
export interface Note {
  title: string;
  body: string;
  open: "tray" | "today" | "tomorrow" | "check_in";
}

// sent: Apple took it. gone: Apple says the token is no longer valid (410, or 400 BadDeviceToken), so the device is
// deleted. failed: anything else (Apple down, a bad key); the ping is tried again by a later run.
export type Sent = { status: "sent" } | { status: "gone" } | { status: "failed"; detail: string };

export interface Apns {
  // `collapseId` is the same for every try of one notification, so a repeat replaces the first on the phone.
  send(device: { token: string; environment: Environment }, note: Note, collapseId: string): Promise<Sent>;
  close(): void;
}

export const APPLE_HOSTS: Record<Environment, string> = {
  sandbox: "https://api.sandbox.push.apple.com",
  production: "https://api.push.apple.com",
};

// Apple wants a new token at most every 60 minutes and at least every 20; ours is renewed after 30.
const TOKEN_MINUTES = 30;

// Apple refuses a notification over 4 KB of JSON (413 PayloadTooLarge); a reminder's details can be 2,000 characters,
// up to 8 KB. The title and body are cut to fit, never through a letter, well under it with the rest of the payload.
// Sizes are of the text as JSON, as Apple measures it: a line break or quote is 2 bytes there, a control character 6.
const TITLE_BYTES = 500;
const BODY_BYTES = 2500;
const letters = new Intl.Segmenter();
const encoder = new TextEncoder();
const jsonBytes = (text: string): number => encoder.encode(JSON.stringify(text)).length;
export function cutTo(text: string, bytes: number): string {
  if (jsonBytes(text) <= bytes) return text;
  let kept = "";
  for (const { segment } of letters.segment(text)) {
    if (jsonBytes(kept + segment + "…") > bytes) break;
    kept += segment;
  }
  return `${kept.trimEnd()}…`;
}

// `hosts` are Apple's and `timeoutMs` its wait; tests pass a local server's, and a short wait.
export function apns(key: ApnsKey, clock: () => Date = () => new Date(), hosts = APPLE_HOSTS, timeoutMs = 10_000): Apns {
  let signingKey: Promise<CryptoKey> | undefined;
  let token: { value: string; madeAt: number } | undefined;
  const sessions = new Map<Environment, ClientHttp2Session>();

  async function bearer(): Promise<string> {
    const now = clock().getTime();
    if (token !== undefined && now - token.madeAt < TOKEN_MINUTES * 60_000) return token.value;
    signingKey ??= importPKCS8(key.privateKey, "ES256");
    let signWith: CryptoKey;
    try {
      signWith = await signingKey;
    } catch (error) {
      // A key that can't be read is tried again next time (fixed in Railway), not kept failing.
      signingKey = undefined;
      throw error;
    }
    const value = await new SignJWT({})
      .setProtectedHeader({ alg: "ES256", kid: key.keyId })
      .setIssuer(key.teamId)
      .setIssuedAt(Math.floor(now / 1000))
      .sign(signWith);
    token = { value, madeAt: now };
    return value;
  }

  // One connection per APNs server, kept open as Apple asks; a closed one is opened again.
  function session(environment: Environment): ClientHttp2Session {
    const open = sessions.get(environment);
    if (open !== undefined && !open.closed && !open.destroyed) return open;
    const made = connect(hosts[environment]);
    const forget = (): boolean => sessions.delete(environment);
    made.on("error", forget);
    made.on("close", forget);
    sessions.set(environment, made);
    return made;
  }

  return {
    async send(device, note, collapseId) {
      const alert = { title: cutTo(note.title, TITLE_BYTES), body: cutTo(note.body, BODY_BYTES) };
      const payload = JSON.stringify({ aps: { alert, sound: "default" }, open: note.open });
      // A key that can't be read fails this send, as Apple being down does, rather than the whole run.
      try {
        const headers = {
          ":method": "POST",
          ":path": `/3/device/${device.token}`,
          authorization: `bearer ${await bearer()}`,
          "apns-topic": key.topic,
          "apns-push-type": "alert",
          "apns-priority": "10",
          "apns-collapse-id": collapseId,
        };
        const { status, body } = await post(session(device.environment), headers, payload, timeoutMs);
        if (status === 200) return { status: "sent" };
        const reason = reasonOf(body);
        if (status === 410 || (status === 400 && reason === "BadDeviceToken")) return { status: "gone" };
        return { status: "failed", detail: `APNs answered ${String(status)} ${reason}` };
      } catch (error) {
        return { status: "failed", detail: error instanceof Error ? error.message : String(error) };
      }
    },
    close() {
      for (const open of sessions.values()) open.close();
      sessions.clear();
    },
  };
}

function post(
  session: ClientHttp2Session,
  headers: Record<string, string>,
  payload: string,
  timeoutMs: number,
): Promise<{ status: number; body: string }> {
  return new Promise((resolve, reject) => {
    const request = session.request(headers);
    let status = 0;
    let body = "";
    request.setEncoding("utf8");
    let ended = false;
    // The wait running out ends it here: closing the stream alone may only say "end", with no answer.
    request.setTimeout(timeoutMs, () => {
      reject(new Error(`APNs didn't answer in ${String(timeoutMs / 1000)} seconds`));
      request.close();
    });
    request.on("close", () => {
      if (!ended) reject(new Error("APNs closed the request with no answer"));
    });
    request.on("response", (h) => {
      status = Number(h[":status"]);
    });
    request.on("data", (chunk: string) => {
      body += chunk;
    });
    request.on("end", () => {
      ended = true;
      resolve({ status, body });
    });
    request.on("error", reject);
    request.end(payload);
  });
}

// Apple's reason for a refusal ({"reason":"BadDeviceToken"}), or "" when there is none.
function reasonOf(body: string): string {
  try {
    const parsed: unknown = JSON.parse(body);
    return typeof parsed === "object" && parsed !== null && "reason" in parsed ? String(parsed.reason) : "";
  } catch {
    return "";
  }
}
