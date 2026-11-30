import type { NextResponse } from "next/server";
import { validationError } from "@/lib/errors";
import { requireRole, type Actor } from "@/modules/auth/server/require-role";
import type { Me } from "@/modules/auth/schemas";
import { idempotencyKeySchema } from "@/modules/money/schemas";
import { FOUNDER_WRITERS } from "../schemas";

/** Owner-only guard for founder writes (API.md: /founders O and A read, never M; D-127). */
export async function requireFounderWriter(
  request: Request,
  { idempotent = false }: { idempotent?: boolean } = {},
): Promise<{ me: Me; actor: Actor; key: string; response?: never } | { response: NextResponse }> {
  const auth = await requireRole(request, FOUNDER_WRITERS);
  if (auth.response) return { response: auth.response };
  if (!idempotent) return { me: auth.me, actor: auth.actor, key: "" };
  const key = idempotencyKeySchema.safeParse(request.headers.get("Idempotency-Key") ?? undefined);
  if (!key.success) return { response: validationError(key.error) };
  return { me: auth.me, actor: auth.actor, key: key.data };
}
