import type { NextRequest } from "next/server";
import { MANAGERS, act } from "@/modules/results/server/route-helpers";
import { overrideSchema } from "@/modules/year-end/schemas";
import { setOverride } from "@/modules/year-end/server/year-end";

export const dynamic = "force-dynamic";

/** POST /api/v1/year-end/override `{ academicYearId, studentId, action, toClassId, reason }` (O, M). */
export const POST = (request: NextRequest) => act(request, MANAGERS, overrideSchema, setOverride);
