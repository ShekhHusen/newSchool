import type { Role } from "@/lib/roles";

/** PRD §4: students view O/M/A (T own classes); admission, edit, TC, re-admission O/M. */
export const STUDENT_EDITORS: readonly Role[] = ["owner", "manager"];
export const STUDENT_OFFICE: readonly Role[] = ["owner", "manager", "accountant"];
