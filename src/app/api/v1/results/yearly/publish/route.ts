import type { NextRequest } from "next/server";
import { MANAGERS, act } from "@/modules/results/server/route-helpers";
import { yearQuerySchema } from "@/modules/results/schemas";
import { publishYear } from "@/modules/results/server/results";

export const dynamic = "force-dynamic";

/** POST /api/v1/results/yearly/publish `{ yearId, classId }` (O, M): stores the yearly result. */
export const POST = (request: NextRequest) =>
  act(request, MANAGERS, yearQuerySchema, async (actor, body) => ({
    publicationId: await publishYear(actor, body),
  }));
