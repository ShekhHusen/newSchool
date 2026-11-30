import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { accountErrorResponse, requireOwner } from "@/modules/accounts/server/route-helpers";
import { imagePath, imageUploadSchema } from "@/modules/organization/schemas";
import { createImageUpload } from "@/modules/organization/server/school";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/school/images `{ kind, contentType, size }` (Owner): a one-time signed
 * upload URL inside the school's folder (PNG/JPG, 2 MB; the bucket enforces both).
 * The browser uploads, then saves the returned path with PATCH /school.
 */
export async function POST(request: NextRequest) {
  const owner = await requireOwner(request);
  if (owner.response) return owner.response;
  const parsed = imageUploadSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const path = imagePath(
      owner.actor.schoolId,
      parsed.data.kind,
      parsed.data.contentType,
      crypto.randomUUID(),
    );
    const upload = await createImageUpload(path);
    return NextResponse.json({ data: upload }, { headers: { "Cache-Control": "no-store" } });
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
