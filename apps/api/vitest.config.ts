import { defineConfig } from "vitest/config";

// Unit tests: no database. Integration tests have their own config (vitest.integration.config.ts).
export default defineConfig({
  test: {
    include: ["src/**/*.test.ts", "test/**/*.test.ts"],
    exclude: ["test/integration/**", "node_modules/**"],
    setupFiles: ["test/support/time-zone-data.ts"],
  },
});
