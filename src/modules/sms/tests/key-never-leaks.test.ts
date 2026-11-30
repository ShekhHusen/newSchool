import { NextRequest } from "next/server";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { sealSecret, webhookContext } from "../server/secret-box";
import { signWebhook } from "../server/webhook";

/*
 * The saved API key must never come back: not in any API answer, log line, error message
 * or anything sent to the database (so no audit row can hold it). The database side is
 * checked in supabase/tests/sms_messages.sql (audit rows hold only "key changed").
 * Fake values only.
 */
const FAKE_KEY = "FAKE-provider-key-for-tests-9876543289";
const SCHOOL = "6f1f6c3e-0000-4000-8000-0000000000aa";
const HOOK = "6f1f6c3e-0000-4000-8000-0000000000bb";
const APP_SECRET = Buffer.alloc(32, 3).toString("base64");

const state = vi.hoisted(() => ({
  roles: ["owner"] as string[],
  calls: [] as { fn: string; args: Record<string, unknown> }[],
  row: null as Record<string, unknown> | null,
  fail: false,
  webhookSecretEnc: "",
}));

vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-000000000001",
    username: "owner",
    fullName: "Fake Owner",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: SCHOOL, name: "Fake School" },
    settings: {},
  }),
}));

// One fake database for both clients. It answers like the SQL functions, but also echoes
// the stored encrypted key back, to prove the API shapes its own answer.
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  if (state.fail) return { data: null, error: { code: "XX000", message: "database exploded" } };
  const settings = () => ({
    provider: "http",
    enabled: true,
    sender_id: "SCHOOL",
    api_url: "https://sms.example.com/send",
    http_method: "POST",
    content_type: "json",
    headers_template: '{"Authorization":"Bearer {api_key}"}',
    body_template: '{"to":"{to}","text":"{text}"}',
    id_path: null,
    key_saved: Boolean(state.row?.api_key_enc),
    key_last2: state.row?.api_key_last2 ?? null,
    key_updated_at: null,
    webhook_id: HOOK,
    webhook_secret_saved: false,
    daily_cap: 500,
    minute_cap: 30,
    queued_today: 0,
    api_key_enc: state.row?.api_key_enc ?? null, // a careless database: the API must drop it
  });
  switch (fn) {
    case "sms_settings_save":
      state.row = { api_key_enc: args.p_api_key_enc, api_key_last2: args.p_api_key_last2 };
      return { data: settings(), error: null };
    case "sms_settings_get":
      return { data: settings(), error: null };
    case "sms_worker_poll_list":
      return { data: [], error: null };
    case "sms_worker_claim":
      return {
        data: {
          messages: [
            { id: "m1", school_id: SCHOOL, recipient: "9801111001", body: "Hi", attempts: 1 },
          ],
          providers: { [SCHOOL]: { ...settings(), provider: "http" } },
        },
        error: null,
      };
    case "sms_worker_result":
      return { data: "retry", error: null };
    case "sms_webhook_lookup":
      return { data: { school_id: SCHOOL, secret_enc: state.webhookSecretEnc }, error: null };
    case "sms_status_report":
      return { data: "updated", error: null };
    default:
      return { data: null, error: null };
  }
}

vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));

const logged: string[] = [];
const httpBody = {
  provider: "http",
  apiUrl: "https://sms.example.com/send",
  headersTemplate: '{"Authorization":"Bearer {api_key}"}',
  bodyTemplate: '{"to":"{to}","text":"{text}"}',
  dailyCap: 500,
  minuteCap: 30,
};
const put = (body: unknown) =>
  new NextRequest("http://localhost/api/v1/integrations/sms", {
    method: "PUT",
    body: JSON.stringify(body),
  });
const get = () => new NextRequest("http://localhost/api/v1/integrations/sms");

beforeEach(() => {
  vi.stubEnv("SMS_ENCRYPTION_KEY", APP_SECRET);
  vi.stubEnv("SMS_CRON_SECRET", "fake-cron-secret-for-tests-only-00000");
  state.roles = ["owner"];
  state.calls = [];
  state.fail = false;
  logged.length = 0;
  for (const level of ["log", "info", "warn", "error", "debug"] as const) {
    vi.spyOn(console, level).mockImplementation((...parts: unknown[]) => {
      logged.push(
        parts.map((part) => (part instanceof Error ? part.message : String(part))).join(" "),
      );
    });
  }
});
afterEach(() => {
  vi.restoreAllMocks();
  vi.unstubAllEnvs();
});

const sealedKey = () => String(state.row?.api_key_enc ?? "");
const leaks = (text: string) =>
  text.includes(FAKE_KEY) || (sealedKey().length > 0 && text.includes(sealedKey()));
const everythingSent = () => JSON.stringify(state.calls);

describe("T5.2 the saved API key never leaks", () => {
  it("save and read: answers show only 'Key saved' and the last 2 characters", async () => {
    const route = await import("@/app/api/v1/integrations/sms/route");
    const saved = await route.PUT(put({ ...httpBody, apiKey: FAKE_KEY }));
    const savedText = await saved.text();
    expect(saved.status).toBe(200);
    expect(sealedKey()).toMatch(/^v1\./);
    expect(leaks(savedText)).toBe(false);
    expect(JSON.parse(savedText).data).toMatchObject({ keySaved: true, keyHint: "••89" });
    expect(savedText).not.toContain("api_key_enc");

    const read = await route.GET(get());
    const readText = await read.text();
    expect(read.status).toBe(200);
    expect(leaks(readText)).toBe(false);
  });

  it("the database (and so every audit row) never receives the plain key", async () => {
    const route = await import("@/app/api/v1/integrations/sms/route");
    await route.PUT(put({ ...httpBody, apiKey: FAKE_KEY }));
    expect(everythingSent()).not.toContain(FAKE_KEY);
    const save = state.calls.find((call) => call.fn === "sms_settings_save");
    expect(save?.args).toMatchObject({ p_key_action: "set", p_api_key_last2: "89" });
    // Saving again without a key keeps it ("keep"): no key at all goes to the database.
    await route.PUT(put(httpBody));
    expect(state.calls.at(-1)?.args).toMatchObject({ p_key_action: "keep", p_api_key_enc: null });
  });

  it("error answers and log lines do not hold the key", async () => {
    const route = await import("@/app/api/v1/integrations/sms/route");
    const refused = await route.PUT(
      put({
        ...httpBody,
        apiKey: FAKE_KEY,
        headersTemplate: `{"Authorization":"Bearer ${FAKE_KEY}"}`,
      }),
    );
    expect(refused.status).toBe(422);
    expect(await refused.text()).not.toContain(FAKE_KEY);

    state.fail = true;
    const failed = await route.PUT(put({ ...httpBody, apiKey: FAKE_KEY }));
    expect(failed.status).toBe(500);
    expect(await failed.text()).not.toContain(FAKE_KEY);
    expect(logged.join("\n")).not.toContain(FAKE_KEY);
  });

  it("the worker sends with the key but stores and logs errors without it", async () => {
    const route = await import("@/app/api/v1/integrations/sms/route");
    await route.PUT(put({ ...httpBody, apiKey: FAKE_KEY }));
    const { runSmsWorker } = await import("../server/worker");
    const { write } = await import("../server/db");
    let sentHeader = "";
    const echo = (async (_url: string, init: RequestInit) => {
      sentHeader = (init.headers as Record<string, string>).Authorization ?? "";
      return new Response(`invalid key ${FAKE_KEY}`, { status: 500 });
    }) as unknown as typeof fetch;
    state.calls = [];
    const summary = await runSmsWorker({ school: SCHOOL }, { call: write, fetchImpl: echo });
    expect(sentHeader).toBe(`Bearer ${FAKE_KEY}`);
    expect(summary).toMatchObject({ claimed: 1, retry: 1 });
    const result = state.calls.find((call) => call.fn === "sms_worker_result");
    expect(String(result?.args.p_error)).toContain("[hidden]");
    expect(everythingSent()).not.toContain(FAKE_KEY);
    expect(logged.join("\n")).not.toContain(FAKE_KEY);
  });

  it("Manager, Accountant and Teacher get 403 on settings, test-send and process", async () => {
    const route = await import("@/app/api/v1/integrations/sms/route");
    const test = await import("@/app/api/v1/integrations/sms/test/route");
    const processRoute = await import("@/app/api/v1/sms/process/route");
    const secret = await import("@/app/api/v1/integrations/sms/webhook-secret/route");
    for (const role of ["manager", "accountant", "teacher"]) {
      state.roles = [role];
      const answers = await Promise.all([
        route.GET(get()),
        route.PUT(put(httpBody)),
        test.POST(
          new NextRequest("http://localhost/api/v1/integrations/sms/test", {
            method: "POST",
            headers: { "Idempotency-Key": "fake-key-0001" },
            body: JSON.stringify({ to: "9801111001" }),
          }),
        ),
        processRoute.POST(
          new NextRequest("http://localhost/api/v1/sms/process", { method: "POST" }),
        ),
        secret.POST(
          new NextRequest("http://localhost/api/v1/integrations/sms/webhook-secret", {
            method: "POST",
          }),
        ),
      ]);
      expect(answers.map((answer) => answer.status)).toEqual([403, 403, 403, 403, 403]);
    }
    expect(state.calls).toHaveLength(0);
  });

  it("worker route needs the cron secret", async () => {
    const worker = await import("@/app/api/v1/sms/worker/route");
    const without = await worker.POST(
      new NextRequest("http://localhost/api/v1/sms/worker", { method: "POST" }),
    );
    const wrong = await worker.POST(
      new NextRequest("http://localhost/api/v1/sms/worker", {
        method: "POST",
        headers: { "x-cron-secret": "nope" },
      }),
    );
    expect([without.status, wrong.status]).toEqual([401, 401]);
    expect(state.calls).toHaveLength(0);
  });

  it("webhook: bad signature and replay refused, a signed report is stored", async () => {
    const secret = "fake-webhook-secret-value";
    state.webhookSecretEnc = sealSecret(secret, webhookContext(SCHOOL));
    const hook = await import("@/app/api/v1/webhooks/sms/[hook]/route");
    const body = '{"ref":"mock-1","status":"delivered"}';
    const send = (timestamp: string, signature: string) =>
      hook.POST(
        new NextRequest(`http://localhost/api/v1/webhooks/sms/${HOOK}`, {
          method: "POST",
          body,
          headers: { "x-sms-timestamp": timestamp, "x-sms-signature": signature },
        }),
        { params: Promise.resolve({ hook: HOOK }) },
      );
    const now = String(Math.floor(Date.now() / 1000));
    const old = String(Math.floor(Date.now() / 1000) - 3600);
    expect((await send(now, "0".repeat(64))).status).toBe(401);
    expect((await send(old, signWebhook(secret, old, body))).status).toBe(401);
    expect(state.calls.some((call) => call.fn === "sms_status_report")).toBe(false);
    const good = await send(now, signWebhook(secret, now, body));
    expect(good.status).toBe(200);
    expect(state.calls.find((call) => call.fn === "sms_status_report")?.args).toMatchObject({
      p_school: SCHOOL,
      p_ref: "mock-1",
      p_status: "delivered",
    });
    expect(leaks(await good.text())).toBe(false);
  });
});
