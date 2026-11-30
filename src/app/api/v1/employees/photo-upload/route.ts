import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { photoUploadSchema } from "@/modules/employees/schemas";
import { EDITORS, requireEmployeeRole } from "@/modules/employees/server/route-helpers";
import { createImageUpload } from "@/modules/organization/server/school";

export const dynamic = "force-dynamic";

/**
 * POST /api/v1/employees/photo-upload `{ contentType, size }` (O, M): one-time signed
 * upload URL in the school's private folder; the form then saves `photo_path`.
 */
export async function POST(request: NextRequest) {
  const auth = await requireEmployeeRole(request, EDITORS);
  if (auth.response) return auth.response;
  const parsed = photoUploadSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const extension = parsed.data.contentType === "image/png" ? "png" : "jpg";
    const path = `${auth.actor.schoolId}/employee-${crypto.randomUUID()}.${extension}`;
    return NextResponse.json(
      { data: await createImageUpload(path) },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
