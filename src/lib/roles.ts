/** Roles from PRD §4 and D-007. A user may hold several. The Principal uses "manager". */
export const ROLES = ["owner", "manager", "accountant", "teacher"] as const;
export type Role = (typeof ROLES)[number];
