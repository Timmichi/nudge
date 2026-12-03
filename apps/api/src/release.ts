// The commit this server was built from: RELEASE, which the Dockerfile sets from the GIT_SHA build argument.
// A local run has none, so it says "unknown" (an empty value counts as unset). /health reports it, so a deploy can
// prove which commit an environment runs, and Sentry uses it as the release.
export function buildCommit(env: Record<string, string | undefined>): string {
  return env.RELEASE || "unknown";
}
