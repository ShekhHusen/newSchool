import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError, validationError } from "@/lib/errors";
import { createServerSupabase } from "@/lib/supabase/server";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { siblingSchema } from "@/modules/students/schemas";
import { STUDENT_EDITORS, STUDENT_OFFICE } from "@/modules/students/server/roles";
import { linkSibling, siblingSuggestions, unlinkFamily } from "@/modules/students/server/students";

export const dynamic = "force-dynamic";
type Context = { params: Promise<{ id: string }> };
const headers = { "Cache-Control": "no-store" };

async function idOf(context: Context) {
  const parsed = z.uuid().safeParse((await context.params).id);
  return parsed.success ? parsed.data : null;
}

/** GET /api/v1/students/:id/siblings: suggestions by guardian name and phone (O, M, A). */
export async function GET(request: NextRequest, context: Context) {
  const auth = await requireRole(request, STUDENT_OFFICE);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This student was not found.");
  const rows = await siblingSuggestions(await createServerSupabase(), id);
  return NextResponse.json({ data: { rows } }, { headers });
}

/** POST /api/v1/students/:id/siblings `{ siblingId }` (O, M): link into one family; audited. */
export async function POST(request: NextRequest, context: Context) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This student was not found.");
  const parsed = siblingSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    await linkSibling(auth.actor, id, parsed.data.siblingId);
    return NextResponse.json({ data: { linked: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}

/** DELETE /api/v1/students/:id/siblings (O, M): takes the student out of the family. */
export async function DELETE(request: NextRequest, context: Context) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  const id = await idOf(context);
  if (!id) return apiError("NOT_FOUND", "This student was not found.");
  try {
    await unlinkFamily(auth.actor, id);
    return NextResponse.json({ data: { unlinked: true } }, { headers });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
