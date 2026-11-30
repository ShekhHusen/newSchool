import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { attachmentPath, uploadUrlSchema } from "@/modules/attachments/schemas";
import { createUpload } from "@/modules/attachments/server/attachments";
import { requireRole } from "@/modules/auth/server/require-role";
import { MONEY_POSTERS, NO_STORE, moneyErrorResponse } from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/attachments/upload-url `{ ownerType, contentType, size }` (O, A): a
 * one-time signed upload URL in the school's private folder (D-051). The browser then
 * uploads and calls POST /api/v1/attachments with the returned path.
 */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = uploadUrlSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const path = attachmentPath(
      auth.actor.schoolId,
      body.data.ownerType,
      body.data.contentType,
      crypto.randomUUID(),
    );
    return NextResponse.json({ data: await createUpload(path) }, { headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
