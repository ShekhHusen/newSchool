import { screenDef, type ScreenDef } from "@/config/form-fields";
import type { Role } from "@/lib/roles";
import { createServerSupabase } from "@/lib/supabase/server";
import { loadScreenConfig } from "@/modules/form-config/server/load-config";

/** Whether the optional remark field of an attendance screen is on for this school (D-045). */
export async function remarkEnabled(
  screen: "student_attendance" | "employee_attendance",
  roles: readonly Role[],
): Promise<boolean> {
  const config = await loadScreenConfig(
    await createServerSupabase(),
    screenDef(screen) as ScreenDef,
    roles,
  );
  return config.fields.some((field) => field.key === "remark" && field.enabled);
}
