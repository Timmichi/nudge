import { defineConfig } from "vitest/config";

// Integration tests use a real Postgres. global-setup refuses any database not ending in _test.
export default defineConfig({
  test: {
    include: ["test/integration/**/*.test.ts"],
    globalSetup: ["test/support/global-setup.ts"],
    setupFiles: ["test/support/time-zone-data.ts", "test/support/ended-repeats.ts"],
    fileParallelism: false,
  },
});
