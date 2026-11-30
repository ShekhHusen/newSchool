import type { NextRequest } from "next/server";
import { MANAGERS, act } from "@/modules/results/server/route-helpers";
import { verifySchema } from "@/modules/results/schemas";
import { verifySheet } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** POST /api/v1/marks/verify `{ examSubjectId, sectionId }` (O, M): submitted -> verified. */
export const POST = (request: NextRequest) => act(request, MANAGERS, verifySchema, verifySheet);
