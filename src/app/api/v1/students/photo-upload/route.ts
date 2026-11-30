import { NextResponse, type NextRequest } from "next/server";
import { validationError } from "@/lib/errors";
import { accountErrorResponse } from "@/modules/accounts/server/route-helpers";
import { requireRole } from "@/modules/auth/server/require-role";
import { photoUploadSchema } from "@/modules/employees/schemas";
import { createImageUpload } from "@/modules/organization/server/school";
import { STUDENT_EDITORS } from "@/modules/students/server/roles";

export const dynamic = "force-dynamic";

/** POST /api/v1/students/photo-upload `{ contentType, size }` (O, M): signed upload URL. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, STUDENT_EDITORS);
  if (auth.response) return auth.response;
  const parsed = photoUploadSchema.safeParse(await request.json().catch(() => null));
  if (!parsed.success) return validationError(parsed.error);
  try {
    const extension = parsed.data.contentType === "image/png" ? "png" : "jpg";
    const path = `${auth.actor.schoolId}/student-${crypto.randomUUID()}.${extension}`;
    return NextResponse.json(
      { data: await createImageUpload(path) },
      { headers: { "Cache-Control": "no-store" } },
    );
  } catch (cause) {
    return accountErrorResponse(cause);
  }
}
