import { describe, expect, it } from "vitest";
import { signInToStaging } from "../evals/inspector/staging.js";

// The chat inspector's staging sign-in (evals/inspector/staging.ts): the token Nudge Staging copies, pasted on the Mac.
// Only the refusals, which happen before anything is sent; a token that passes them goes to staging's API, which checks
// its signature. Staging's Supabase is ashfqjsvlgqandaqdvxq (apps/ios/Config/Staging.values.xcconfig).
const STAGING = "https://ashfqjsvlgqandaqdvxq.supabase.co/auth/v1";
const now = new Date("2026-12-21T12:00:00Z");
const token = (claims: Record<string, unknown>) =>
  ["eyJhbGciOiJFUzI1NiJ9", Buffer.from(JSON.stringify(claims)).toString("base64url"), "signature"].join(".");
const exp = (minutes: number) => now.getTime() / 1000 + minutes * 60;

describe("signInToStaging", () => {
  // Break: the issuer not checked, so a production sign-in pasted by mistake is sent to staging (and would work there
  // if staging ever trusted production's keys), or the inspector talks to the wrong place.
  it("turns away a sign-in from another Supabase project, production's included", async () => {
    const said = await signInToStaging(token({ sub: "you", iss: "https://anotherproject.supabase.co/auth/v1", exp: exp(30) }), now);
    expect(said).toEqual({ problem: "That sign-in isn't from Nudge Staging. Copy it from Nudge Staging's Settings.", keep: false });
  });

  // Break: a run-out sign-in kept, so every message answers 401 instead of the page asking for a new one.
  it("turns away a sign-in that has run out", async () => {
    expect(await signInToStaging(token({ sub: "you", iss: STAGING, exp: exp(-1) }), now)).toEqual({ problem: "Your sign-in has run out (it lasts an hour). Copy a new one from Nudge Staging and paste it here.", keep: false });
  });

  // Break: half a paste (or something else on the clipboard) sent as a bearer token.
  it.each(["", "not a token", "a.b.c", token({ sub: "you", iss: STAGING })])("turns away %j, which isn't a sign-in", async (pasted) => {
    expect(await signInToStaging(pasted, now)).toEqual({ problem: "That isn't a sign-in. Copy it again from Nudge Staging and paste it whole.", keep: false });
  });
});
