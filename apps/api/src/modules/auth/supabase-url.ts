// SUPABASE_URL, checked once at startup. The server sends its secret key there (deleting an account) and fetches the
// keys that check sign-ins from it, so plain HTTP would let anyone on the way read the key or forge sign-ins. HTTP is
// allowed only on this computer, for local fakes.
const loopbackHosts = new Set(["127.0.0.1", "localhost", "[::1]"]);

export function secureSupabaseUrl(value: string): string {
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    throw new Error(`SUPABASE_URL isn't a web address. It is the Supabase project's URL, e.g. https://abcd.supabase.co.`);
  }
  if (url.protocol === "https:") return value;
  if (url.protocol === "http:" && loopbackHosts.has(url.hostname)) return value;
  throw new Error(`SUPABASE_URL must start with https:// (plain http only for localhost), e.g. https://abcd.supabase.co.`);
}
