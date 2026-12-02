import { buildApp, logRedaction } from "./app.js";

const supabaseUrl = process.env.SUPABASE_URL;
if (supabaseUrl === undefined || supabaseUrl === "") {
  throw new Error("SUPABASE_URL is not set. It is the Supabase project's URL, e.g. https://abcd.supabase.co.");
}
const port = Number(process.env.PORT ?? 3000);
const app = buildApp({ auth: { supabaseUrl } }, { logger: { redact: logRedaction } });

await app.listen({ port, host: "0.0.0.0" });
