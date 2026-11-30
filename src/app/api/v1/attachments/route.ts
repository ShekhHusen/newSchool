import { NextResponse, type NextRequest } from "next/server";
import { apiError, validationError } from "@/lib/errors";
import { attachmentSchema, listSchema } from "@/modules/attachments/schemas";
import { listAttachments } from "@/modules/attachments/server/attachments";
import { requireRole } from "@/modules/auth/server/require-role";
import {
  MONEY_POSTERS,
  MONEY_READERS,
  NO_STORE,
  moneyErrorResponse,
  post,
} from "@/modules/money/server/money";

export const dynamic = "force-dynamic";

/** GET /api/v1/attachments?ownerType&ownerId (O, M, A): files with 5-minute signed links. */
export async function GET(request: NextRequest) {
  const auth = await requireRole(request, MONEY_READERS);
  if (auth.response) return auth.response;
  const query = listSchema.safeParse(Object.fromEntries(request.nextUrl.searchParams));
  if (!query.success) return validationError(query.error);
  try {
    const rows = await listAttachments(query.data.ownerType, query.data.ownerId);
    return NextResponse.json({ data: { rows } }, { headers: NO_STORE });
  } catch {
    return apiError("INTERNAL", "Could not load the files.");
  }
}

/** POST /api/v1/attachments (O, A): records an uploaded file; at most 3 per record; audited. */
export async function POST(request: NextRequest) {
  const auth = await requireRole(request, MONEY_POSTERS);
  if (auth.response) return auth.response;
  const body = attachmentSchema.safeParse(await request.json().catch(() => null));
  if (!body.success) return validationError(body.error);
  try {
    const id = await post<string>("attachment_add", {
      p_actor: auth.actor.userId,
      p_owner_type: body.data.ownerType,
      p_owner_id: body.data.ownerId,
      p_path: body.data.path,
      p_file_name: body.data.fileName,
      p_content_type: body.data.contentType,
      p_size: body.data.size,
      p_ip: auth.actor.ip,
    });
    return NextResponse.json({ data: { id } }, { status: 201, headers: NO_STORE });
  } catch (cause) {
    return moneyErrorResponse(cause);
  }
}
