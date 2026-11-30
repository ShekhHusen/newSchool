import type { NextRequest } from "next/server";
import { OWNER, act } from "@/modules/results/server/route-helpers";
import { unverifySchema } from "@/modules/results/schemas";
import { unverifySheet } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** POST /api/v1/marks/unverify `{ examSubjectId, sectionId, reason }` (Owner): back to open. */
export const POST = (request: NextRequest) => act(request, OWNER, unverifySchema, unverifySheet);
