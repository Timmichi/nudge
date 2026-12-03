import { initSentry } from "../../src/sentry.js";

// Run as its own process by sentry.test.ts: with Sentry on, an unhandled promise rejection must still end
// the process. The DSN points at a closed local port, so nothing leaves the Mac.
initSentry({ SENTRY_DSN: "http://public@127.0.0.1:9/1", APP_ENV: "test", RELEASE: "test" });
setInterval(() => {}, 1000); // Keeps the process alive unless something ends it.
void Promise.reject(new Error("a promise nobody handles"));
