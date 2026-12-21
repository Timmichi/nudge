import js from "@eslint/js";
import { defineConfig } from "eslint/config";
import tseslint from "typescript-eslint";

export default defineConfig(
  // .stryker-tmp and reports: StrykerJS's sandbox and report (pnpm mutate). The chat inspector's page script runs in
  // the browser, outside the TypeScript project.
  { ignores: ["dist", "node_modules", ".stryker-tmp", "reports", "evals/inspector/page.js"] },
  js.configs.recommended,
  tseslint.configs.strictTypeChecked,
  {
    languageOptions: {
      parserOptions: { projectService: { allowDefaultProject: ["eslint.config.js"] }, tsconfigRootDir: import.meta.dirname },
    },
  },
);
