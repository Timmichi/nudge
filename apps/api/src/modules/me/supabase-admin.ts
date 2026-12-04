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
