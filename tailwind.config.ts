import type { Config } from "tailwindcss";

// Tailwind stays on 3.4 (D-010). Every value points at a variable in
// src/styles/theme.css (D-031); never add raw colours or fonts here.
// Tailwind's default palette and fonts are replaced, so `bg-red-500` or
// `font-mono` do not exist.
const config: Config = {
  content: ["./src/**/*.{ts,tsx}"],
  theme: {
    colors: {
      transparent: "transparent",
      current: "currentColor",
      primary: {
        DEFAULT: "var(--primary)",
        strong: "var(--primary-strong)",
        soft: "var(--primary-soft)",
      },
      "on-primary": "var(--on-primary)",
      ink: { DEFAULT: "var(--text)", muted: "var(--text-muted)" },
      line: { DEFAULT: "var(--border)", strong: "var(--border-strong)" },
      bg: "var(--bg)",
      surface: "var(--surface)",
      overlay: "var(--overlay)",
      alert: { DEFAULT: "var(--alert)", strong: "var(--alert-strong)", soft: "var(--alert-soft)" },
    },
    fontFamily: {
      ui: "var(--font-ui)",
    },
    fontSize: {
      xs: "var(--text-xs)",
      sm: "var(--text-sm)",
      base: "var(--text-base)",
      lg: "var(--text-lg)",
      xl: "var(--text-xl)",
    },
    fontWeight: {
      normal: "var(--weight-normal)",
      medium: "var(--weight-medium)",
      semibold: "var(--weight-strong)",
    },
    extend: {
      borderRadius: { DEFAULT: "var(--radius)" },
      boxShadow: { pop: "var(--shadow-pop)" },
      spacing: { topbar: "var(--topbar-h)" },
      height: { row: "var(--row-h)", tap: "var(--tap-h)" },
      minHeight: { row: "var(--row-h)", tap: "var(--tap-h)" },
      width: { sidebar: "var(--sidebar-w)", "sidebar-collapsed": "var(--sidebar-w-collapsed)" },
      transitionDuration: { DEFAULT: "var(--motion)" },
    },
  },
  plugins: [],
};

export default config;
