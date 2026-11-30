import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { SMS_DISABLED_MESSAGE, SMS_MOCK_BLOCKED_MESSAGE } from "../schemas";

/*
 * D-132 (owner decision on D-131): on the live app (NODE_ENV production) the Mock provider is
 * refused for ALL sending. Every SMS write route passes p_allow_mock false there (the database
 * refuses, see supabase/tests/phase6_cleanup.sql), the status says off with a clear message,
 * the settings answer says off, and the worker fails Mock rows instead of "sending" them.
 * Development and tests keep Mock. Fake values only.
 */
const SCHOOL = "6f1f6c3e-0000-4000-8000-0000000000c1";
const STUDENT = "6f1f6c3e-0000-4000-8000-0000000000c2";

const state = vi.hoisted(() => ({
  roles: ["owner"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  provider: "mock" as string,
}));

vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000c3",
    username: "owner",
    fullName: "Fake Owner",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: SCHOOL, name: "Fake School" },
    settings: {},
  }),
}));

async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  switch (fn) {
    case "sms_status": {
      const blocked = state.provider === "mock" && args.p_allow_mock !== true;
      return {
        data: {
          enabled: state.provider !== "none" && !blocked,
          provider: state.provider,
          mock_blocked: blocked,
        },
        error: null,
      };
    }
    case "reminder_sms_prepare":
      return { data: { id: STUDENT, full_name: "Fake Kid", due_paisa: 150000 }, error: null };
    case "reminder_context":
      return { data: { template: "Pay {amount}", school_name: "Fake School" }, error: null };
    case "portal_settings_get":
      return { data: { enabled: true, sms_enabled: true }, error: null };
    default:
      return { data: { id: "m1", status: "queued" }, error: null };
  }
}

vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

const post = (url: string, body: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method: "POST",
    body: JSON.stringify(body),
    headers: {
      "content-type": "application/json",
      "Idempotency-Key": "idem-mock-prod-0001",
      "x-forwarded-for": "10.9.9.9",
    },
  });
const get = (url: string) => new NextRequest(`http://localhost${url}`);

beforeEach(() => {
  state.roles = ["owner"];
  state.calls = [];
  state.provider = "mock";
  vi.spyOn(console, "info").mockImplementation(() => undefined);
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllEnvs();
});

const allowMockOf = (fn: string) =>
  state.calls.filter((call) => call.fn === fn).map((call) => call.args.p_allow_mock);

describe("D-132 every SMS write passes p_allow_mock (false on the live app)", () => {
  it("test-send, announcement and reminder by SMS: true in development, false in production", async () => {
    const test = await import("@/app/api/v1/integrations/sms/test/route");
    const announce = await import("@/app/api/v1/messages/announcements/route");
    const remind = await import("@/app/api/v1/collection-reminders/sms/route");
    state.roles = ["owner"];
    const send = async () => {
      await test.POST(post("/api/v1/integrations/sms/test", { to: "9801111001" }));
      await announce.POST(
        post("/api/v1/messages/announcements", { audience: { kind: "staff" }, text: "Hi" }),
      );
      await remind.POST(post("/api/v1/collection-reminders/sms", { studentId: STUDENT }));
    };
    await send();
    vi.stubEnv("NODE_ENV", "production");
    await send();
    for (const fn of [
      "sms_test_enqueue",
      "sms_announcement_send",
      "reminder_sms_prepare",
      "reminder_sms_enqueue",
    ]) {
      expect(allowMockOf(fn), fn).toEqual([true, false]);
    }
  });
});

describe("D-132 status and settings say SMS is off with Mock on the live app", () => {
  it("status: off with the Mock message in production, on in development", async () => {
    const route = await import("@/app/api/v1/sms/status/route");
    const dev = await (await route.GET(get("/api/v1/sms/status"))).json();
    expect(dev.data).toMatchObject({ enabled: true, mockBlocked: false, message: null });
    vi.stubEnv("NODE_ENV", "production");
    const live = await (await route.GET(get("/api/v1/sms/status"))).json();
    expect(live.data).toMatchObject({
      enabled: false,
      provider: "mock",
      mockBlocked: true,
      message: SMS_MOCK_BLOCKED_MESSAGE,
    });
    state.provider = "none";
    const none = await (await route.GET(get("/api/v1/sms/status"))).json();
    expect(none.data).toMatchObject({ enabled: false, message: SMS_DISABLED_MESSAGE });
    expect(allowMockOf("sms_status")).toEqual([true, false, false]);
  });

  it("Parent Portal settings: SMS off and the Mock warning in production", async () => {
    const route = await import("@/app/api/v1/portal-settings/route");
    vi.stubEnv("NODE_ENV", "production");
    const live = await (await route.GET(get("/api/v1/portal-settings"))).json();
    expect(live.data).toMatchObject({ sms_enabled: false, mock_blocked: true });
    state.provider = "http";
    const real = await (await route.GET(get("/api/v1/portal-settings"))).json();
    expect(real.data).toMatchObject({ sms_enabled: true, mock_blocked: false });
  });

  it("SMS Settings answer: Mock is 'off' on the live app, a real provider is not", async () => {
    const { publicSettings } = await import("../server/settings");
    const row = {
      provider: "mock" as const,
      enabled: true,
      sender_id: null,
      api_url: null,
      http_method: "POST" as const,
      content_type: "json" as const,
      headers_template: null,
      body_template: null,
      id_path: null,
      key_saved: false,
      key_last2: null,
      key_updated_at: null,
      webhook_id: null,
      webhook_secret_saved: false,
      daily_cap: 500,
      minute_cap: 30,
      queued_today: 0,
    };
    expect(publicSettings(row, true)).toMatchObject({ enabled: true, mockBlocked: false });
    expect(publicSettings(row, false)).toMatchObject({ enabled: false, mockBlocked: true });
    expect(publicSettings({ ...row, provider: "http" }, false)).toMatchObject({
      enabled: true,
      mockBlocked: false,
    });
  });
});

describe("D-132 the worker never 'sends' with Mock on the live app", () => {
  it("a Mock row fails with a clear error and no retry; no outbox, no delivery poll", async () => {
    const { MOCK_REFUSED_ERROR, runSmsWorker } = await import("../server/worker");
    const calls: { fn: string; args: Record<string, unknown> }[] = [];
    const call = async <T>(fn: string, args: Record<string, unknown>): Promise<T> => {
      calls.push({ fn, args });
      if (fn === "sms_worker_claim") {
        return {
          messages: [{ id: "m1", school_id: "s1", recipient: "9801111001", body: "Hi", attempts: 1 }],
          providers: { s1: { provider: "mock" } },
        } as T;
      }
      if (fn === "sms_worker_result") return "failed" as T;
      return [] as T;
    };
    const summary = await runSmsWorker({}, { call, allowMock: false, mockOutbox: true });
    expect(summary).toMatchObject({ claimed: 1, sent: 0, failed: 1 });
    expect(calls.find((c) => c.fn === "sms_worker_result")?.args).toMatchObject({
      p_id: "m1",
      p_ok: false,
      p_error: MOCK_REFUSED_ERROR,
      p_retry: false,
    });
    expect(calls.some((c) => c.fn === "sms_mock_outbox_add")).toBe(false);
    expect(calls.some((c) => c.fn === "sms_worker_poll_list")).toBe(false);
  });

  it("the default worker allows Mock only outside production", async () => {
    const { allowMockSms } = await import("../server/db");
    expect(allowMockSms()).toBe(true);
    vi.stubEnv("NODE_ENV", "production");
    expect(allowMockSms()).toBe(false);
  });
});
