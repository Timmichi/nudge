// Deletes a Supabase sign-in with the project's secret key, through Supabase's admin API. The key is a server
// secret (SUPABASE_SECRET_KEY); it never reaches the phone or the logs.
export type DeleteSignIn = (userId: string) => Promise<"deleted" | "failed">;

export function supabaseSignInDeleter(supabaseUrl: string, secretKey: string, fetchImpl: typeof fetch = fetch): DeleteSignIn {
  const base = `${supabaseUrl.replace(/\/+$/, "")}/auth/v1/admin/users`;
  return async (userId) => {
    try {
      const res = await fetchImpl(`${base}/${encodeURIComponent(userId)}`, {
        method: "DELETE",
        // Supabase's new secret keys (sb_secret_…) go in the apikey header only: they aren't JWTs.
        headers: { apikey: secretKey },
        signal: AbortSignal.timeout(5000),
      });
      // 404: the sign-in is already gone (an earlier try got this far), which is what we wanted.
      return res.ok || res.status === 404 ? "deleted" : "failed";
    } catch {
      return "failed";
    }
  };
}
