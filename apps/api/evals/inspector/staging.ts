// The chat inspector's staging mode: your own staging account, signed in with the token Nudge Staging copies from
// Settings › Staging › "Copy sign-in for the chat inspector" (Tim's option A, 2026-12-20). The token is kept in
// ~/.config/nudge/staging-session, readable by you only, and goes nowhere but staging's API: never to the page, a log
// or the repo. It lasts up to an hour; staging then answers 401 and the page asks for a fresh one.
import { chmodSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";
import { Account } from "../client.js";
import { apiDir } from "../harness.js";

const SESSION_FILE = join(homedir(), ".config/nudge/staging-session");

// Staging's API and Supabase addresses, as Nudge Staging has them (apps/ios/Config/Staging.values.xcconfig), so the
// inspector talks to the same staging as the app. The file writes "https:/$()/" for "https://" (xcconfig comments).
function stagingValues(): { api: string; supabase: string } {
  const lines = readFileSync(join(apiDir, "../ios/Config/Staging.values.xcconfig"), "utf8").split("\n");
  const value = (name: string): string => {
    const line = lines.find((l) => l.startsWith(`${name} = `));
    if (line === undefined) throw new Error(`No ${name} in apps/ios/Config/Staging.values.xcconfig.`);
    return line.slice(name.length + 3).split(" //")[0]?.trim().replace("/$()/", "//") ?? "";
  };
  return { api: value("API_BASE_URL"), supabase: value("SUPABASE_URL") };
}

export interface StagingSignIn {
  account: Account;
  // When the token runs out, as Supabase wrote it in the token.
  until: Date;
}

// The account the token signs in, with your friends' names; or what's wrong with the token, in words for the page.
// Only a token Supabase made for staging is taken: one from production (another issuer) or one already run out is
// turned away before anything is sent.
export async function signInToStaging(token: string, now: Date): Promise<StagingSignIn | string> {
  const { api, supabase } = stagingValues();
  const claims = claimsOf(token);
  if (claims === null) return "That isn't a sign-in. Copy it again from Nudge Staging and paste it whole.";
  if (claims.iss !== `${supabase}/auth/v1`) return "That sign-in isn't from Nudge Staging. Copy it from Nudge Staging's Settings.";
  const until = new Date(claims.exp * 1000);
  if (until <= now) return "That sign-in has run out. Copy a new one from Nudge Staging.";
  const account = new Account(api, token, claims.sub, null, 0);
  const list = await account.call("GET", "/v1/friends");
  if (list.status === 401) return "Staging didn't accept that sign-in. Copy a new one from Nudge Staging.";
  if (list.status !== 200) return `Couldn't reach staging (it answered ${String(list.status)}). Try again.`;
  for (const { id, shortName } of (list.json as { groups: { friends: { id: string; shortName: string }[] }[] }).groups.flatMap((g) => g.friends)) {
    account.names.set(id, shortName);
    account.friendIds.set(shortName, id);
  }
  return { account, until };
}

// What the token says about itself (the part between its two dots): who, from where, until when. Not checked here:
// staging's API checks the signature on every call.
function claimsOf(token: string): { sub: string; iss: string; exp: number } | null {
  try {
    const claims = JSON.parse(Buffer.from(token.split(".")[1] ?? "", "base64url").toString("utf8")) as Record<string, unknown>;
    const { sub, iss, exp } = claims;
    return typeof sub === "string" && typeof iss === "string" && typeof exp === "number" ? { sub, iss, exp } : null;
  } catch {
    return null;
  }
}

// The saved token, or null for none.
export function savedToken(): string | null {
  try {
    const token = readFileSync(SESSION_FILE, "utf8").trim();
    return token === "" ? null : token;
  } catch {
    return null;
  }
}

// Keeps the token for the next start, readable by you only (the folder too: ~/.config/nudge holds the eval key).
export function saveToken(token: string): void {
  mkdirSync(join(homedir(), ".config/nudge"), { recursive: true, mode: 0o700 });
  writeFileSync(SESSION_FILE, token, { mode: 0o600 });
  chmodSync(SESSION_FILE, 0o600);
}

// Run out (staging answered 401): forgotten, so the next start doesn't try it again.
export function forgetToken(): void {
  rmSync(SESSION_FILE, { force: true });
}
