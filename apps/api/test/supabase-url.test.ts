import { describe, expect, it } from "vitest";
import { secureSupabaseUrl } from "../src/modules/auth/supabase-url.js";

// The secret key (account deletion) and the sign-in keys (JWKS) travel to SUPABASE_URL, so it must be HTTPS. Plain
// HTTP is allowed only on this computer, for local fakes (CodeRabbit on #80; the same rule scripts/dev-api.sh keeps).
describe("SUPABASE_URL", () => {
  it("accepts an https address", () => {
    expect(secureSupabaseUrl("https://abcd.supabase.co")).toBe("https://abcd.supabase.co");
  });

  it.each(["http://127.0.0.1:54321", "http://localhost:54321", "http://[::1]:54321"])("accepts %s, on this computer", (url) => {
    expect(secureSupabaseUrl(url)).toBe(url);
  });

  it.each(["http://abcd.supabase.co", "http://localhost.evil.example", "abcd.supabase.co", "ftp://abcd.supabase.co"])(
    "refuses %s",
    (url) => {
      expect(() => secureSupabaseUrl(url)).toThrow(/SUPABASE_URL/);
    },
  );
});
