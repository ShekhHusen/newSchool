import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { accessOf, canOpenPath } from "@/config/modules";
import { resolveSettings } from "@/config/settings";
import { getPublicEnv } from "@/lib/env";
import { contentSecurityPolicy, crossSiteWrite, makeNonce } from "@/lib/security-headers";
import type { Database } from "@/lib/supabase/database.types";
import { SESSION_COOKIES } from "@/modules/auth/config";
import { AUTH_MESSAGES } from "@/modules/auth/messages";
import { decideApiRoute, decideRoute, isApiPath, type RouteDecision } from "@/modules/auth/route-decision";
import { sessionCookieOptions, sessionState } from "@/modules/auth/session-limits";
import { fetchMe } from "@/modules/auth/server/me";
import { formatServerTiming, perfTimingOn, type TimingEntry } from "@/lib/perf/server-timing";

/*
 * Runs before every page and API request (T1.2, SECURITY §2):
 * refreshes the Supabase session cookie, enforces the 12-hour and 60-minute limits,
 * signs out inactive users, sends a user who must change the password to that
 * screen, sends an Owner (or anyone with an authenticator) to /two-factor until the
 * session is at aal2 (T7.4; the database refuses such a session too), and shows 403 for a page of a module the user's roles cannot open.
 * Route handlers still check roles themselves and RLS has the final word.
 */
export async function middleware(request: NextRequest) {
  // Speed measuring (PERF_TIMING=1 only): this middleware's own steps on the answer.
  const steps: TimingEntry[] | null = perfTimingOn() ? [] : null;
  const begin = steps ? performance.now() : 0;
  const env = getPublicEnv();
  // T7.4: a fresh CSP nonce per request; Next.js puts it on its own scripts.
  const csp = contentSecurityPolicy({
    nonce: makeNonce(),
    dev: process.env.NODE_ENV !== "production",
    supabaseUrl: env.NEXT_PUBLIC_SUPABASE_URL,
  });
  const secure = (target: NextResponse) => {
    target.headers.set("Content-Security-Policy", csp);
    if (steps) {
      const header = formatServerTiming([...steps, { name: "mw.total", dur: performance.now() - begin }]);
      if (header) target.headers.set("Server-Timing", header);
    }
    return target;
  };
  const forward = () => {
    const headers = new Headers(request.headers); // includes refreshed session cookies
    headers.set("Content-Security-Policy", csp);
    return NextResponse.next({ request: { headers } });
  };
  if (request.nextUrl.pathname.startsWith("/api/") && crossSiteWrite(request.method, request.headers)) {
    return secure(
      NextResponse.json(
        { error: { code: "FORBIDDEN", message: "This request did not come from SchoolFlow." } },
        { status: 403, headers: { "Cache-Control": "no-store" } },
      ),
    );
  }
  return secure(await route(request, env, forward, steps));
}

/** Runs one step and, when measuring, records its time (the answer is unchanged). */
async function step<T>(steps: TimingEntry[] | null, name: string, work: () => Promise<T>): Promise<T> {
  if (!steps) return work();
  const begin = performance.now();
  try {
    return await work();
  } finally {
    steps.push({ name, dur: performance.now() - begin });
  }
}

async function route(
  request: NextRequest,
  env: ReturnType<typeof getPublicEnv>,
  forward: () => NextResponse,
  steps: TimingEntry[] | null,
): Promise<NextResponse> {
  let response = forward();
  const supabase = createServerClient<Database>(
    env.NEXT_PUBLIC_SUPABASE_URL,
    env.NEXT_PUBLIC_SUPABASE_ANON_KEY,
    {
      cookies: {
        getAll: () => request.cookies.getAll(),
        setAll: (list) => {
          for (const { name, value } of list) request.cookies.set(name, value);
          response = forward();
          for (const { name, value, options } of list) response.cookies.set(name, value, options);
        },
      },
    },
  );

  const path = request.nextUrl.pathname;
  const { data } = await step(steps, "mw.claims", () => supabase.auth.getClaims());
  const signedIn = Boolean(data?.claims?.sub);
  // D-161: on /api/* only the sign-in is checked here (CSRF was checked before); the
  // route guard runs the request's only get_me() and decides the rest.
  // (decideApiRoute never asks to move the idle clock, so no session hours or time are needed.)
  if (isApiPath(path)) return answer(decideApiRoute({ path, signedIn }), request, response, supabase, 0, 0);
  const now = Date.now();
  // undefined = the database did not answer: do not sign anyone out for a bad connection.
  const me = signedIn
    ? await step(steps, "mw.get_me", () => fetchMe(supabase)).catch(() => undefined)
    : null;
  // Session limits are school settings (T1.4); defaults when the database did not answer.
  const settings = resolveSettings(me?.settings);
  const session = signedIn
    ? sessionState(
        request.cookies.get(SESSION_COOKIES.startedAt)?.value,
        request.cookies.get(SESSION_COOKIES.lastSeenAt)?.value,
        now,
        { sessionHours: settings.session_max_hours, idleMinutes: settings.session_idle_minutes },
      )
    : "missing";

  const decision = decideRoute({
    path,
    signedIn,
    session,
    me: me === undefined ? "unknown" : me ? { mustChangePassword: me.mustChangePassword, twoFactor: me.twoFactor } : null,
    canOpen: me ? canOpenPath(path, accessOf(me)) : true,
  });

  return answer(decision, request, response, supabase, settings.session_max_hours, now);
}

/** Turns a decision into the answer (pages and APIs; unchanged for pages). */
async function answer(
  decision: RouteDecision,
  request: NextRequest,
  response: NextResponse,
  supabase: ReturnType<typeof createServerClient<Database>>,
  sessionHours: number,
  now: number,
): Promise<NextResponse> {
  switch (decision.kind) {
    case "next":
      if (decision.touch && request.headers.get("next-router-prefetch") !== "1") {
        response.cookies.set(
          SESSION_COOKIES.lastSeenAt,
          String(now),
          sessionCookieOptions(process.env.NODE_ENV === "production", sessionHours),
        );
      }
      return response;
    case "redirect":
      return withCookies(NextResponse.redirect(new URL(decision.to, request.url)), response);
    case "forbidden":
      return withCookies(
        NextResponse.rewrite(new URL("/forbidden", request.url), { status: 403 }),
        response,
      );
    case "api-error":
      return withCookies(
        NextResponse.json(
          { error: { code: decision.code, message: decision.message } },
          { status: decision.status, headers: { "Cache-Control": "no-store" } },
        ),
        response,
      );
    case "end-session": {
      await supabase.auth.signOut({ scope: "local" });
      const ended = decision.api
        ? NextResponse.json(
            { error: { code: "UNAUTHENTICATED", message: AUTH_MESSAGES.sessionExpired } },
            { status: 401, headers: { "Cache-Control": "no-store" } },
          )
        : NextResponse.redirect(new URL(`/login?reason=${decision.reason}`, request.url));
      withCookies(ended, response);
      ended.cookies.delete(SESSION_COOKIES.startedAt);
      ended.cookies.delete(SESSION_COOKIES.lastSeenAt);
      return ended;
    }
  }
}

/** Copies refreshed (or cleared) Supabase cookies onto a redirect or error response. */
function withCookies(target: NextResponse, source: NextResponse): NextResponse {
  for (const cookie of source.cookies.getAll()) target.cookies.set(cookie);
  return target;
}

export const config = {
  // T7.2: the service worker, manifest and offline page are public static files.
  matcher: [
    "/((?!_next/static|_next/image|favicon.ico|fonts/|sw\\.js|manifest\\.webmanifest|offline\\.html|offline\\.css|.*\\.(?:png|jpg|svg|ico|woff2)$).*)",
  ],
};
