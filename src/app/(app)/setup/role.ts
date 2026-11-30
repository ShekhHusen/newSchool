import type { Me } from "@/modules/auth/schemas";

/** PRD §4: Owner and Accountant edit fee setup, heads and banks; Manager views. */
export const canEditMoney = (me: Me) =>
  me.roles.includes("owner") || me.roles.includes("accountant");
