import { describe, expect, it } from "vitest";
import {
  audienceSchema,
  isSafeProviderUrl,
  messageText,
  normalizeMobile,
  settingsBodySchema,
} from "../schemas";
import { smsLength } from "../segments";
import { createHttpProvider, fillTemplate, redact } from "../server/providers/http";
import { createMockProvider } from "../server/providers/mock";
import { encryptionKey, encryptionReady, openSecret, sealSecret } from "../server/secret-box";
import { signWebhook, verifyWebhook } from "../server/webhook";

// Obviously fake values only.
const FAKE_KEY = "FAKE-test-key-not-real-0123456789";
const APP_KEY = Buffer.alloc(32, 7);
const base = { provider: "http" as const, dailyCap: 500, minuteCap: 30 };

describe("SMS length (Unicode segments)", () => {
  it("counts plain text as GSM-7: 160 in one SMS, 153 per part after", () => {
    expect(smsLength("")).toMatchObject({ segments: 0 });
    expect(smsLength("a".repeat(160))).toMatchObject({
      encoding: "GSM-7",
      segments: 1,
      remaining: 0,
    });
    expect(smsLength("a".repeat(161))).toMatchObject({ segments: 2, perSegment: 153 });
    expect(smsLength("a".repeat(306))).toMatchObject({ segments: 2, remaining: 0 });
  });
  it("counts extension characters twice", () => {
    expect(smsLength("{}").units).toBe(4);
    expect(smsLength("€".repeat(80))).toMatchObject({ units: 160, segments: 1 });
  });
  it("switches to Unicode (70 / 67) for any other character, emoji as two", () => {
    expect(smsLength("Namaste नमस्ते")).toMatchObject({ encoding: "Unicode", segments: 1 });
    expect(smsLength("x".repeat(70) + "’")).toMatchObject({ encoding: "Unicode", segments: 2 });
    expect(smsLength("😀").units).toBe(2);
  });
  it("refuses a message longer than 6 parts", () => {
    expect(messageText.safeParse("a".repeat(918)).success).toBe(true);
    expect(messageText.safeParse("a".repeat(919)).success).toBe(false);
    expect(messageText.safeParse("   ").success).toBe(false);
  });
});

describe("numbers and URLs", () => {
  it("normalises Nepal mobile numbers like the database", () => {
    expect(normalizeMobile("+977-980-1111001")).toBe("9801111001");
    expect(normalizeMobile("00977 9761111001")).toBe("9761111001");
    expect(normalizeMobile("061-555555")).toBeNull();
    expect(normalizeMobile("980111100")).toBeNull();
    expect(normalizeMobile(null)).toBeNull();
  });
  it("blocks names known to resolve to private or loopback addresses (T5.4 DNS note)", () => {
    for (const bad of [
      "https://127.0.0.1.nip.io/send",
      "https://10-0-0-5.sslip.io/send",
      "https://app.localtest.me/send",
      "https://lvh.me/send",
      "https://metadata.google.internal/computeMetadata",
      "https://printer.localdomain/x",
      "https://router.home.arpa/x",
    ]) {
      expect(isSafeProviderUrl(bad), bad).toBe(false);
    }
    // Documented limit: a public-looking name whose DNS answer is private is NOT caught here.
    expect(isSafeProviderUrl("https://some-public-looking-name.com/send")).toBe(true);
  });

  it("allows only public https provider addresses", () => {
    expect(isSafeProviderUrl("https://sms.example.com/api/send")).toBe(true);
    for (const bad of [
      "http://sms.example.com/send",
      "https://localhost/send",
      "https://127.0.0.1/send",
      "https://[::1]/send",
      "https://user:pass@sms.example.com/",
      "https://router.local/send",
      "https://intranet/send",
      "not a url",
    ]) {
      expect(isSafeProviderUrl(bad), bad).toBe(false);
    }
  });
});

describe("settings body (Owner)", () => {
  const http = {
    ...base,
    apiUrl: "https://sms.example.com/send",
    bodyTemplate: '{"to":"{to}","text":"{text}"}',
  };
  it("accepts mock and none without a URL", () => {
    expect(settingsBodySchema.safeParse({ ...base, provider: "mock" }).success).toBe(true);
    expect(settingsBodySchema.safeParse({ ...base, provider: "none" }).success).toBe(true);
  });
  it("needs a URL, a body with {text} and JSON headers for HTTP", () => {
    expect(settingsBodySchema.safeParse(http).success).toBe(true);
    expect(settingsBodySchema.safeParse({ ...http, apiUrl: undefined }).success).toBe(false);
    expect(settingsBodySchema.safeParse({ ...http, bodyTemplate: '{"to":"{to}"}' }).success).toBe(
      false,
    );
    expect(settingsBodySchema.safeParse({ ...http, headersTemplate: "Bearer x" }).success).toBe(
      false,
    );
    expect(settingsBodySchema.safeParse({ ...http, apiUrl: "https://10.0.0.5/send" }).success).toBe(
      false,
    );
  });
  it("refuses the key typed into a template, without repeating the key", () => {
    const result = settingsBodySchema.safeParse({
      ...http,
      apiKey: FAKE_KEY,
      headersTemplate: JSON.stringify({ Authorization: `Bearer ${FAKE_KEY}` }),
    });
    expect(result.success).toBe(false);
    expect(JSON.stringify(result.error?.issues)).not.toContain(FAKE_KEY);
  });
  it("caps: daily 1-20000, per minute 1-300", () => {
    expect(settingsBodySchema.safeParse({ ...base, provider: "mock", dailyCap: 0 }).success).toBe(
      false,
    );
    expect(
      settingsBodySchema.safeParse({ ...base, provider: "mock", minuteCap: 301 }).success,
    ).toBe(false);
  });
});

describe("audience", () => {
  const id = "6f1f6c3e-0000-4000-8000-000000000001";
  it("keeps only the ids the kind needs", () => {
    expect(audienceSchema.parse({ kind: "staff", classId: id })).toEqual({ kind: "staff" });
    expect(audienceSchema.parse({ kind: "class", classId: id, sectionId: id })).toEqual({
      kind: "class",
      classId: id,
    });
    expect(audienceSchema.safeParse({ kind: "section", classId: id }).success).toBe(false);
    expect(audienceSchema.safeParse({ kind: "class" }).success).toBe(false);
  });
});

describe("secret box (AES-256-GCM with the app secret)", () => {
  it("opens only with the same key and school", () => {
    const sealed = sealSecret(FAKE_KEY, "school-a:sms_api_key", APP_KEY);
    expect(sealed).not.toContain(FAKE_KEY);
    expect(openSecret(sealed, "school-a:sms_api_key", APP_KEY)).toBe(FAKE_KEY);
    expect(() => openSecret(sealed, "school-b:sms_api_key", APP_KEY)).toThrow();
    expect(() => openSecret(sealed, "school-a:sms_api_key", Buffer.alloc(32, 8))).toThrow();
  });
  it("needs SMS_ENCRYPTION_KEY of 32 bytes", () => {
    expect(encryptionReady({})).toBe(false);
    expect(encryptionReady({ SMS_ENCRYPTION_KEY: Buffer.alloc(16).toString("base64") })).toBe(
      false,
    );
    expect(encryptionKey({ SMS_ENCRYPTION_KEY: APP_KEY.toString("base64") })).toHaveLength(32);
  });
});

describe("delivery webhook signature", () => {
  const secret = "fake-webhook-secret";
  const body = '{"ref":"mock-1","status":"delivered"}';
  const now = 1_800_000_000;
  const ts = String(now);
  it("accepts a fresh, correctly signed report", () => {
    const signature = signWebhook(secret, ts, body);
    expect(verifyWebhook({ secret, timestamp: ts, signature, body, nowSeconds: now + 10 })).toBe(
      "ok",
    );
    expect(
      verifyWebhook({
        secret,
        timestamp: ts,
        signature: `sha256=${signature}`,
        body,
        nowSeconds: now,
      }),
    ).toBe("ok");
  });
  it("refuses a bad signature, a changed body and a missing header", () => {
    const signature = signWebhook(secret, ts, body);
    expect(
      verifyWebhook({ secret: "other", timestamp: ts, signature, body, nowSeconds: now }),
    ).toBe("bad_signature");
    expect(
      verifyWebhook({
        secret,
        timestamp: ts,
        signature,
        body: body.replace("delivered", "failed"),
        nowSeconds: now,
      }),
    ).toBe("bad_signature");
    expect(verifyWebhook({ secret, timestamp: null, signature, body, nowSeconds: now })).toBe(
      "bad_signature",
    );
    expect(verifyWebhook({ secret, timestamp: ts, signature: null, body, nowSeconds: now })).toBe(
      "bad_signature",
    );
  });
  it("refuses a replay outside the 5-minute window", () => {
    const signature = signWebhook(secret, ts, body);
    expect(verifyWebhook({ secret, timestamp: ts, signature, body, nowSeconds: now + 301 })).toBe(
      "stale",
    );
    expect(verifyWebhook({ secret, timestamp: ts, signature, body, nowSeconds: now - 301 })).toBe(
      "stale",
    );
  });
});

describe("mock provider", () => {
  it("sends, reports delivered, fails numbers ending in 0000, tells a balance", async () => {
    const mock = createMockProvider();
    expect(await mock.send({ to: "9801111001", text: "Hi", ref: "abc" })).toEqual({
      ok: true,
      providerId: "mock-abc",
    });
    expect(await mock.status?.("mock-abc")).toBe("delivered");
    expect(await mock.send({ to: "9801110000", text: "Hi", ref: "x" })).toMatchObject({
      ok: false,
      retry: false,
    });
    expect(await mock.balance?.()).toEqual({ credits: 1000 });
  });
});

describe("generic HTTP adapter", () => {
  type Call = { url: string; init: RequestInit };
  const fakeFetch = (status: number, answer: string, calls: Call[] = []) =>
    (async (url: string, init: RequestInit) => {
      calls.push({ url, init });
      return new Response(answer, { status });
    }) as unknown as typeof fetch;
  const config = {
    apiUrl: "https://sms.example.com/send",
    method: "POST" as const,
    contentType: "json" as const,
    headersTemplate: '{"Authorization":"Bearer {api_key}"}',
    bodyTemplate: '{"to":"{to_intl}","text":"{text}","from":"{sender}","ref":"{ref}"}',
    idPath: "data.id",
    senderId: "SCHOOL",
  };

  it("fills the templates with escaped values and reads the message id", async () => {
    const calls: Call[] = [];
    const provider = createHttpProvider(
      config,
      FAKE_KEY,
      fakeFetch(200, '{"data":{"id":"p-77"}}', calls),
    );
    const result = await provider.send({ to: "9801111001", text: 'Say "hi"\nnow', ref: "m1" });
    expect(result).toEqual({ ok: true, providerId: "p-77" });
    expect(JSON.parse(String(calls[0]?.init.body))).toEqual({
      to: "9779801111001",
      text: 'Say "hi"\nnow',
      from: "SCHOOL",
      ref: "m1",
    });
    expect((calls[0]?.init.headers as Record<string, string>).Authorization).toBe(
      `Bearer ${FAKE_KEY}`,
    );
  });

  it("URL-encodes values for GET and form bodies", async () => {
    const calls: Call[] = [];
    const get = createHttpProvider(
      {
        ...config,
        method: "GET",
        apiUrl: "https://sms.example.com/send?to={to}&msg={text}&key={api_key}",
      },
      FAKE_KEY,
      fakeFetch(200, "OK", calls),
    );
    await get.send({ to: "9801111001", text: "A & B", ref: "m2" });
    expect(calls[0]?.url).toBe(
      `https://sms.example.com/send?to=9801111001&msg=A%20%26%20B&key=${FAKE_KEY}`,
    );
    expect(
      fillTemplate(
        "t={text}",
        { to: "", to_intl: "", text: "a=b", sender: "", api_key: "", ref: "" },
        encodeURIComponent,
      ),
    ).toBe("t=a%3Db");
  });

  it("retries busy answers, not refusals, and never puts the key in the error", async () => {
    const echo = `bad key ${FAKE_KEY} / ${encodeURIComponent(FAKE_KEY)}`;
    const busy = await createHttpProvider(config, FAKE_KEY, fakeFetch(503, echo)).send({
      to: "9801111001",
      text: "x",
      ref: "r",
    });
    const refused = await createHttpProvider(config, FAKE_KEY, fakeFetch(401, echo)).send({
      to: "9801111001",
      text: "x",
      ref: "r",
    });
    expect(busy).toMatchObject({ ok: false, retry: true });
    expect(refused).toMatchObject({ ok: false, retry: false });
    expect(JSON.stringify([busy, refused])).not.toContain(FAKE_KEY);
    expect(redact(`x ${FAKE_KEY} y`, FAKE_KEY)).toBe("x [hidden] y");
  });

  it("network failure is retried; a private address is refused before any call", async () => {
    const down = (async () => {
      throw new TypeError("fetch failed");
    }) as unknown as typeof fetch;
    expect(
      await createHttpProvider(config, FAKE_KEY, down).send({
        to: "9801111001",
        text: "x",
        ref: "r",
      }),
    ).toMatchObject({
      ok: false,
      retry: true,
    });
    const calls: Call[] = [];
    const inner = createHttpProvider(
      { ...config, apiUrl: "https://{text}/x" },
      null,
      fakeFetch(200, "", calls),
    );
    expect(await inner.send({ to: "9801111001", text: "127.0.0.1", ref: "r" })).toMatchObject({
      ok: false,
    });
    expect(calls).toHaveLength(0);
  });
});

describe("worker with the mock provider (queued -> sent -> delivered)", () => {
  it("sends claimed messages, then reports them delivered on the next run", async () => {
    const { runSmsWorker } = await import("../server/worker");
    const calls: { fn: string; args: Record<string, unknown> }[] = [];
    let sent: { id: string; provider_message_id: string } | null = null;
    const call = async <T>(fn: string, args: Record<string, unknown>): Promise<T> => {
      calls.push({ fn, args });
      if (fn === "sms_worker_poll_list") {
        return (sent ? [{ ...sent, school_id: "s1", provider: "mock" }] : []) as T;
      }
      if (fn === "sms_worker_claim") {
        return (
          sent
            ? { messages: [], providers: {} }
            : {
                messages: [
                  { id: "m1", school_id: "s1", recipient: "9801111001", body: "Hi", attempts: 1 },
                ],
                providers: { s1: { provider: "mock" } },
              }
        ) as T;
      }
      if (fn === "sms_worker_result") {
        sent = { id: String(args.p_id), provider_message_id: String(args.p_provider_id) };
        return "sent" as T;
      }
      return "updated" as T;
    };
    const first = await runSmsWorker({ school: "s1" }, { call });
    expect(first).toMatchObject({ claimed: 1, sent: 1, delivered: 0 });
    expect(calls.find((c) => c.fn === "sms_worker_result")?.args).toMatchObject({
      p_id: "m1",
      p_ok: true,
      p_provider_id: "mock-m1",
    });
    const second = await runSmsWorker({ school: "s1" }, { call });
    expect(second).toMatchObject({ claimed: 0, delivered: 1 });
    expect(calls.find((c) => c.fn === "sms_status_report")?.args).toMatchObject({
      p_school: "s1",
      p_ref: "mock-m1",
      p_status: "delivered",
    });
  });
});
