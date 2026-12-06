// Deletes a Supabase sign-in with the project's secret key, through Supabase's admin API. The key is a server
// secret (SUPABASE_SECRET_KEY); it never reaches the phone or the logs.
export type DeleteSignIn = (userId: string) => Promise<{ deleted: true } | { deleted: false; reason: string }>;

// The key the server was given, if it can work: Supabase's new secret keys start with sb_secret_. Anything else (unset,
// the old service_role JWT, a paste with spaces or a newline) gives null, so DELETE /v1/me refuses before deleting
// any of your rows instead of deleting them and then failing at Supabase every time.
export function usableSecretKey(value: string | undefined): string | null {
  const key = value?.trim() ?? "";
  return /^sb_secret_\S+$/.test(key) ? key : null;
}

export function supabaseSignInDeleter(supabaseUrl: string, secretKey: string, fetchImpl: typeof fetch = fetch): DeleteSignIn {
  const base = `${supabaseUrl.replace(/\/+$/, "")}/auth/v1/admin/users`;
  return async (userId) => {
    let res: Response;
    try {
      res = await fetchImpl(`${base}/${encodeURIComponent(userId)}`, {
        method: "DELETE",
        // Supabase's new secret keys go in the apikey header only: they aren't JWTs.
        headers: { apikey: secretKey },
        signal: AbortSignal.timeout(5000),
      });
    } catch (error) {
      return { deleted: false, reason: error instanceof Error ? `${error.name}: ${error.message}` : String(error) };
    }
    // Supabase's answer isn't needed; dropping it frees the connection. A failure while dropping it doesn't matter.
    await res.body?.cancel().catch(() => undefined);
    // 404: the sign-in is already gone (an earlier try got this far), which is what we wanted.
    if (res.ok || res.status === 404) return { deleted: true };
    return { deleted: false, reason: `Supabase answered ${String(res.status)}` };
  };
}

// Which Apple account a Supabase sign-in belongs to, so a delete can check that the Apple account confirming it is the
// same one. appleUserId is null for a sign-in with no Apple account behind it (a test user, on the Mac only).
export type AppleIdOf = (
  userId: string,
) => Promise<{ found: true; appleUserId: string | null } | { found: false } | { error: string }>;

export function supabaseAppleIdOf(supabaseUrl: string, secretKey: string, fetchImpl: typeof fetch = fetch): AppleIdOf {
  const base = `${supabaseUrl.replace(/\/+$/, "")}/auth/v1/admin/users`;
  return async (userId) => {
    let res: Response;
    try {
      res = await fetchImpl(`${base}/${encodeURIComponent(userId)}`, {
        headers: { apikey: secretKey },
        signal: AbortSignal.timeout(5000),
      });
    } catch (error) {
      return { error: error instanceof Error ? `${error.name}: ${error.message}` : String(error) };
    }
    // Already gone: an earlier delete got as far as removing the sign-in.
    if (res.status === 404) {
      await res.body?.cancel().catch(() => undefined);
      return { found: false };
    }
    if (!res.ok) {
      await res.body?.cancel().catch(() => undefined);
      return { error: `Supabase answered ${String(res.status)}` };
    }
    // Only a readable list of identities can say "no Apple account": anything else is an error, never a reason to skip
    // confirming with Apple (from CodeRabbit).
    const user: unknown = await res.json().catch(() => null);
    const identities = (user as { identities?: unknown } | null)?.identities;
    if (!Array.isArray(identities)) return { error: "Supabase's answer had no identities list" };
    const readable = identities.every(
      (identity: unknown) =>
        typeof identity === "object" && identity !== null && typeof (identity as { provider?: unknown }).provider === "string",
    );
    if (!readable) return { error: "Supabase's answer had an identity without a provider" };
    const apple = (identities as Record<string, unknown>[]).find((identity) => identity.provider === "apple");
    if (apple === undefined) return { found: true, appleUserId: null };
    // Supabase keeps Apple's own id for the person in identity_data.sub, and as the identity's id (identity_id is
    // Supabase's own uuid for the identity).
    const data = apple.identity_data as { sub?: unknown } | undefined;
    const id = typeof data?.sub === "string" ? data.sub : apple.id;
    return typeof id === "string" && id !== "" ? { found: true, appleUserId: id } : { error: "Apple identity has no id" };
  };
}
