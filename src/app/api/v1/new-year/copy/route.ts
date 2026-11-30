import type { NextRequest } from "next/server";
import type { Role } from "@/lib/roles";
import { copySchema } from "@/modules/new-year/schemas";
import { runCopy } from "@/modules/new-year/server/new-year";
import { act } from "@/modules/results/server/route-helpers";

export const dynamic = "force-dynamic";
const STAFF: readonly Role[] = ["owner", "manager", "accountant"];

/** POST /api/v1/new-year/copy `{ fromId, toId, sections }`: copies; never overwrites; safe to repeat. */
export const POST = (request: NextRequest) => act(request, STAFF, copySchema, runCopy);
