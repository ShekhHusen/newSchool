import { z } from "zod";
import { todayBs } from "@/lib/dates-bs";
import type { Actor } from "@/modules/auth/server/require-role";
import type { ScreenConfig } from "@/modules/form-config/field-config";
import { studentTransportSchema } from "../schemas";
import { assignTransport, endTransport, type AssignResult } from "./assign";

export type TransportChange = z.infer<typeof studentTransportSchema>;

/**
 * The `transport` part of an admission / edit body, read only when the school has the
 * Transport switch on (Configure > Students). Absent = leave as it is.
 */
export function parseStudentTransport(
  raw: unknown,
  config: ScreenConfig,
): { ok: true; change: TransportChange } | { ok: false; error: z.ZodError } {
  const enabled = config.fields.some((field) => field.key === "transport" && field.enabled);
  const body = (raw && typeof raw === "object" ? raw : {}) as Record<string, unknown>;
  if (!enabled || !("transport" in body)) return { ok: true, change: undefined };
  const parsed = studentTransportSchema.safeParse(body.transport);
  if (!parsed.success) {
    return {
      ok: false,
      error: new z.ZodError(
        parsed.error.issues.map((issue) => ({ ...issue, path: ["transport", ...issue.path] })),
      ),
    };
  }
  return { ok: true, change: parsed.data };
}

/**
 * Applies the change after the student is saved (a separate database call: the student
 * stays saved if this fails, and the answer says what went wrong). `null` ends transport
 * with the current BS month as the last month billed.
 */
export async function applyStudentTransport(
  actor: Actor,
  studentId: string,
  change: TransportChange,
): Promise<{ transport?: AssignResult | { ended: true }; transportError?: string }> {
  if (change === undefined) return {};
  try {
    if (change === null) {
      const [year, month] = todayBs().split("-").map(Number);
      await endTransport(actor, studentId, year ?? 0, month ?? 0);
      return { transport: { ended: true } };
    }
    return { transport: await assignTransport(actor, studentId, change) };
  } catch (cause) {
    return {
      transportError: `The student is saved, but transport was not: ${
        cause instanceof Error ? cause.message : "try again on the student's Transport."
      }`,
    };
  }
}
