import { dirname } from "node:path";
import { fileURLToPath } from "node:url";
import { FlatCompat } from "@eslint/eslintrc";

const compat = new FlatCompat({ baseDirectory: dirname(fileURLToPath(import.meta.url)) });

// Folders that only ever run on the server and may use the service-role client.
const serverOnlyFolders = [
  "src/app/api/**",
  "src/modules/*/server/**",
  "src/lib/supabase/admin.ts",
];

const config = [
  { ignores: [".next/**", "node_modules/**", "coverage/**", "next-env.d.ts", "AD_BS DATES/**"] },
  ...compat.extends("next/core-web-vitals", "next/typescript", "prettier"),
  {
    // The service-role key must never reach the browser (SECURITY.md section 6).
    files: ["src/**/*.{ts,tsx}"],
    ignores: serverOnlyFolders,
    rules: {
      "no-restricted-imports": [
        "error",
        {
          patterns: [
            {
              group: ["@/lib/supabase/admin", "**/supabase/admin", "./admin"],
              message:
                "The admin (service-role) client is server-only. Use it in src/app/api or src/modules/*/server.",
            },
          ],
        },
      ],
    },
  },
  {
    files: ["src/**/*.{ts,tsx}"],
    ignores: ["src/lib/supabase/admin.ts"],
    rules: {
      "no-restricted-syntax": [
        "error",
        {
          selector: "MemberExpression[property.name='SUPABASE_SERVICE_ROLE_KEY']",
          message: "Read the service-role key only in src/lib/supabase/admin.ts.",
        },
      ],
    },
  },
];

export default config;
