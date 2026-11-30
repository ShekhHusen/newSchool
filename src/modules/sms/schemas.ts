import { z } from "zod";
import type { Role } from "@/lib/roles";
import { isoDate } from "@/modules/attendance/schemas";
import { MAX_SEGMENTS, smsLength } from "./segments";

/** SMS settings and test-send (D-016): Owner only. */
export const SMS_SETTINGS_USERS: readonly Role[] = ["owner"];
/** Announcements, history and the do-not-SMS list: Owner and Manager. */
export const SMS_MESSAGE_USERS: readonly Role[] = ["owner", "manager"];
/** Is SMS on? (the reminder button follows it): Owner, Manager, Accountant. */
export const SMS_STATUS_USERS: readonly Role[] = ["owner", "manager", "accountant"];

export const SMS_DISABLED_MESSAGE =
  "SMS is not set up. The Owner can connect a provider in Administration > SMS Settings.";

/** D-132: shown instead when the provider is Mock on the live app. */
export const SMS_MOCK_BLOCKED_MESSAGE =
  "SMS is off on this live server because the provider is Mock, which sends nothing real and works only in development and tests. The Owner can connect a real provider in Administration > SMS Settings.";

export const PROVIDERS = [
  { value: "none", label: "None (SMS off)" },
  { value: "mock", label: "Mock provider (tests and demos, sends nothing)" },
  { value: "http", label: "Generic HTTP API" },
] as const;
export type ProviderType = (typeof PROVIDERS)[number]["value"];

export const TEMPLATE_PLACEHOLDERS = [
  "{to}",
  "{to_intl}",
  "{text}",
  "{sender}",
  "{api_key}",
  "{ref}",
] as const;

/** A Nepal mobile number as 98XXXXXXXX, or null (same rule as the database). */
export function normalizeMobile(phone: string | null | undefined): string | null {
  if (!phone) return null;
  let digits = phone.replace(/\D/g, "");
  if (digits.startsWith("00")) digits = digits.slice(2);
  if (digits.startsWith("977")) digits = digits.slice(3);
  return /^9[678]\d{8}$/.test(digits) ? digits : null;
}

/**
 * The provider URL the server will call: https only, no user:password, no IP address and
 * no local or internal host name (so a typo or a bad template cannot reach the server's
 * own network).
 */
export function isSafeProviderUrl(value: string): boolean {
  let url: URL;
  try {
    url = new URL(value);
  } catch {
    return false;
  }
  const host = url.hostname.toLowerCase();
  if (url.protocol !== "https:" || url.username || url.password) return false;
  if (!host.includes(".") || host.includes(":") || /^[\d.]+$/.test(host)) return false;
  if (
    /(^|\.)(localhost|local|internal|lan|home|corp|localdomain|arpa|test|invalid|example)$/.test(
      host,
    )
  ) {
    return false;
  }
  return !PRIVATE_DNS_NAMES.some((name) => host === name || host.endsWith(`.${name}`));
}

/**
 * Public DNS names that are known to answer with a private or loopback address (wildcard
 * "IP in the name" services and loopback helpers), blocked by name (T5.4). This is NOT a
 * full guard: any other name whose DNS answer is a private IP (or changes after the check,
 * DNS rebinding) is not blocked here. Only the Owner can set the URL, it must be https,
 * redirects are refused, and the answer text is never shown beyond 200 characters.
 */
export const PRIVATE_DNS_NAMES = [
  "nip.io",
  "sslip.io",
  "xip.io",
  "traefik.me",
  "localtest.me",
  "lvh.me",
  "vcap.me",
  "lacolhost.com",
  "fbi.com",
  "localhost.direct",
  "metadata.google.internal",
] as const;

const optionalText = (max: number) =>
  z.preprocess(
    (value) => (typeof value === "string" && value.trim() === "" ? undefined : value),
    z.string().trim().max(max, `At most ${max} characters.`).optional(),
  );

const headersObject = (text: string) => {
  try {
    const parsed: unknown = JSON.parse(text);
    return (
      typeof parsed === "object" &&
      parsed !== null &&
      !Array.isArray(parsed) &&
      Object.values(parsed).every((value) => typeof value === "string")
    );
  } catch {
    return false;
  }
};

/**
 * PUT /integrations/sms. `apiKey` is a NEW key (left out = keep the saved one). No message
 * here repeats the key; a key typed into a template instead of {api_key} is refused.
 */
export const settingsBodySchema = z
  .object({
    provider: z.enum(["none", "mock", "http"]),
    senderId: z.preprocess(
      (value) => (typeof value === "string" && value.trim() === "" ? undefined : value),
      z
        .string()
        .trim()
        .max(20, "At most 20 characters.")
        .regex(/^[A-Za-z0-9 ._-]+$/, "Letters, numbers, spaces, dot, dash.")
        .optional(),
    ),
    apiUrl: optionalText(500),
    httpMethod: z.enum(["POST", "GET"]).default("POST"),
    contentType: z.enum(["json", "form"]).default("json"),
    headersTemplate: optionalText(2000),
    bodyTemplate: optionalText(2000),
    idPath: z.preprocess(
      (value) => (typeof value === "string" && value.trim() === "" ? undefined : value),
      z
        .string()
        .trim()
        .regex(/^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+){0,5}$/, "Like data.message_id")
        .optional(),
    ),
    dailyCap: z.coerce.number().int().min(1).max(20000),
    minuteCap: z.coerce.number().int().min(1).max(300),
    apiKey: z
      .string()
      .min(8, "The key is too short.")
      .max(500, "The key is too long.")
      .regex(/^\S+$/, "The key cannot contain spaces.")
      .optional(),
    clearKey: z.boolean().optional(),
  })
  .superRefine((body, ctx) => {
    if (body.provider !== "http") return;
    if (!body.apiUrl) {
      ctx.addIssue({ code: "custom", path: ["apiUrl"], message: "Enter the API URL." });
    } else if (!isSafeProviderUrl(body.apiUrl.replace(/\{[a-z_]+\}/g, "x"))) {
      ctx.addIssue({
        code: "custom",
        path: ["apiUrl"],
        message: "Use the provider's https:// address (no IP address or local name).",
      });
    }
    if (body.httpMethod === "POST" && !body.bodyTemplate) {
      ctx.addIssue({ code: "custom", path: ["bodyTemplate"], message: "Enter the body template." });
    }
    if (body.headersTemplate && !headersObject(body.headersTemplate)) {
      ctx.addIssue({
        code: "custom",
        path: ["headersTemplate"],
        message: 'Write the headers as JSON, e.g. {"Authorization": "Bearer {api_key}"}.',
      });
    }
    const templates = [body.apiUrl, body.headersTemplate, body.bodyTemplate].join("\n");
    if (!templates.includes("{text}")) {
      ctx.addIssue({
        code: "custom",
        path: ["bodyTemplate"],
        message: "Put {text} in the URL or the body.",
      });
    }
    if (body.apiKey && templates.includes(body.apiKey)) {
      ctx.addIssue({
        code: "custom",
        path: ["apiKey"],
        message: "Write {api_key} in the template, not the key itself.",
      });
    }
  });
export type SettingsBody = z.infer<typeof settingsBodySchema>;

export const testBodySchema = z.object({
  to: z
    .string()
    .trim()
    .max(20)
    .refine(
      (value) => normalizeMobile(value) !== null,
      "Enter a Nepal mobile number (98XXXXXXXX).",
    ),
});

export const messageText = z
  .string()
  .trim()
  .min(1, "Write the message.")
  .max(1000, "At most 1000 characters.")
  .refine((text) => smsLength(text).segments <= MAX_SEGMENTS, `At most ${MAX_SEGMENTS} SMS parts.`);

const optionalId = z.preprocess((value) => (value === "" ? undefined : value), z.uuid().optional());

export const audienceSchema = z
  .object({
    kind: z.enum(["guardians", "class", "section", "staff"]),
    classId: optionalId,
    sectionId: optionalId,
  })
  .superRefine((audience, ctx) => {
    if ((audience.kind === "class" || audience.kind === "section") && !audience.classId) {
      ctx.addIssue({ code: "custom", path: ["classId"], message: "Choose the class." });
    }
    if (audience.kind === "section" && !audience.sectionId) {
      ctx.addIssue({ code: "custom", path: ["sectionId"], message: "Choose the section." });
    }
  })
  .transform((audience) => ({
    kind: audience.kind,
    ...(audience.kind === "class" || audience.kind === "section"
      ? { classId: audience.classId }
      : {}),
    ...(audience.kind === "section" ? { sectionId: audience.sectionId } : {}),
  }));
export type Audience = z.infer<typeof audienceSchema>;

export const announcementBodySchema = z.object({ audience: audienceSchema, text: messageText });

export const STATUSES = ["queued", "sent", "delivered", "failed"] as const;
export const PURPOSES = ["announcement", "reminder", "otp", "test"] as const;
export type MessageStatus = (typeof STATUSES)[number];
export type MessagePurpose = (typeof PURPOSES)[number];

const optionalEnum = <T extends readonly [string, ...string[]]>(values: T) =>
  z.preprocess((value) => (value === "" ? undefined : value), z.enum(values).optional());

export const historyQuerySchema = z.object({
  from: isoDate.optional(),
  to: isoDate.optional(),
  status: optionalEnum(STATUSES),
  purpose: optionalEnum(PURPOSES),
  q: z.string().trim().max(20).optional(),
});

export const optOutBodySchema = z.object({
  phone: z
    .string()
    .trim()
    .max(20)
    .refine(
      (value) => normalizeMobile(value) !== null,
      "Enter a Nepal mobile number (98XXXXXXXX).",
    ),
  note: optionalText(200),
});

export const reminderSmsBodySchema = z.object({ studentId: z.uuid() });

/** What GET /integrations/sms answers: never the key, only whether one is saved. */
export type PublicSmsSettings = {
  provider: ProviderType;
  enabled: boolean;
  senderId: string | null;
  apiUrl: string | null;
  httpMethod: "POST" | "GET";
  contentType: "json" | "form";
  headersTemplate: string | null;
  bodyTemplate: string | null;
  idPath: string | null;
  keySaved: boolean;
  keyHint: string | null;
  keyUpdatedAt: string | null;
  webhookPath: string;
  webhookSecretSaved: boolean;
  dailyCap: number;
  minuteCap: number;
  queuedToday: number;
  encryptionReady: boolean;
  /** D-132: the provider is Mock on the live app, so SMS is off. */
  mockBlocked: boolean;
};
