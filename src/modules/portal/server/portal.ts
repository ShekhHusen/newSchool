import type { SupabaseClient } from "@supabase/supabase-js";
import { NextResponse, type NextRequest } from "next/server";
import { apiError } from "@/lib/errors";
import { createAdminSupabase } from "@/lib/supabase/admin";
import { MESSAGES, PORTAL_COOKIE } from "../schemas";
import { tokenHash } from "./crypto";

/*
 * Portal routes talk to the database only through service-role functions that take the
 * session token hash; they never read the staff (Supabase) session, and staff routes
 * never read the portal cookie. The database filters to the number's own children.
 */
const admin = () => createAdminSupabase() as unknown as SupabaseClient;
export const NO_STORE = { "Cache-Control": "no-store" };

export class PortalError extends Error {
  constructor(
    readonly kind: "ended" | "not_found" | "section_off" | "invalid" | "failed",
    message: string,
  ) {
    super(message);
    this.name = "PortalError";
  }
}

type PgError = { code?: string; message: string };

function toPortalError(error: PgError): PortalError {
  if (error.code === "28000") return new PortalError("ended", MESSAGES.ended);
  if (error.code === "P0002") return new PortalError("not_found", "This was not found.");
  if (error.code === "P0001" && error.message.startsWith("PORTAL_SECTION_OFF")) {
    return new PortalError("section_off", MESSAGES.sectionOff);
  }
  if (error.code === "22023" || error.code === "22P02") {
    return new PortalError("invalid", "Some values are not valid.");
  }
  return new PortalError("failed", "Could not load this. Try again.");
}

export async function call<T>(fn: string, args: Record<string, unknown>): Promise<T> {
  const { data, error } = await admin().rpc(fn, args);
  if (error) throw toPortalError(error);
  return data as T;
}

/** The hash of the portal cookie's token, or null (no portal session). */
export function sessionHash(request: NextRequest): string | null {
  const token = request.cookies.get(PORTAL_COOKIE)?.value;
  return token && /^[A-Za-z0-9_-]{40,60}$/.test(token) ? tokenHash(token) : null;
}

export function clearCookie(response: NextResponse): NextResponse {
  response.cookies.set(PORTAL_COOKIE, "", {
    path: "/",
    maxAge: 0,
    httpOnly: true,
    sameSite: "strict",
  });
  return response;
}

export function setCookie(
  response: NextResponse,
  token: string,
  maxAgeSeconds: number,
): NextResponse {
  response.cookies.set(PORTAL_COOKIE, token, {
    path: "/",
    maxAge: maxAgeSeconds,
    httpOnly: true,
    sameSite: "strict",
    secure: process.env.NODE_ENV === "production",
  });
  return response;
}

export function portalErrorResponse(cause: unknown): NextResponse {
  if (cause instanceof PortalError) {
    switch (cause.kind) {
      case "ended":
        return clearCookie(apiError("UNAUTHENTICATED", cause.message));
      case "not_found":
        return apiError("NOT_FOUND", cause.message);
      case "section_off":
        return apiError("FORBIDDEN", cause.message);
      case "invalid":
        return apiError("VALIDATION_ERROR", cause.message);
      default:
        break;
    }
  }
  console.error("portal read failed");
  return apiError("INTERNAL", "Could not load this. Try again.");
}

/** A portal read: needs the portal cookie; runs `fn` with the token hash. */
export async function portalRead(
  request: NextRequest,
  fn: string,
  args: Record<string, unknown> = {},
): Promise<NextResponse> {
  const hash = sessionHash(request);
  if (!hash) return apiError("UNAUTHENTICATED", MESSAGES.ended);
  try {
    const data = await call(fn, { p_token_hash: hash, ...args });
    return NextResponse.json({ data }, { headers: NO_STORE });
  } catch (cause) {
    return portalErrorResponse(cause);
  }
}

/** State-changing portal calls must be JSON (a plain cross-site form cannot send it). */
export const isJson = (request: NextRequest) =>
  (request.headers.get("content-type") ?? "").toLowerCase().startsWith("application/json");
