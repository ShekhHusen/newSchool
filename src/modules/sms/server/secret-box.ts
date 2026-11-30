import { createCipheriv, createDecipheriv, randomBytes } from "node:crypto";

/*
 * Secrets of the SMS settings (provider API key, webhook secret) are encrypted here, on
 * the server, before they reach the database: AES-256-GCM with SMS_ENCRYPTION_KEY from
 * the environment (32 random bytes, base64). It is an app secret of its own, never a
 * Supabase key, and never in git. The school id is bound in as associated data, so a
 * value copied to another school's row does not open.
 */
const VERSION = "v1";

export class SecretConfigError extends Error {
  constructor(message: string) {
    super(message);
    this.name = "SecretConfigError";
  }
}

type Env = Record<string, string | undefined>;

export function encryptionKey(env: Env = process.env): Buffer {
  const raw = env.SMS_ENCRYPTION_KEY;
  if (!raw) {
    throw new SecretConfigError(
      "The server has no SMS_ENCRYPTION_KEY, so the key cannot be stored. See .env.example.",
    );
  }
  const key = Buffer.from(raw, "base64");
  if (key.length !== 32) {
    throw new SecretConfigError("SMS_ENCRYPTION_KEY must be 32 bytes written in base64.");
  }
  return key;
}

export function encryptionReady(env: Env = process.env): boolean {
  try {
    encryptionKey(env);
    return true;
  } catch {
    return false;
  }
}

/** "v1.<iv>.<tag>.<ciphertext>" (base64url parts). */
export function sealSecret(plain: string, context: string, key: Buffer = encryptionKey()): string {
  const iv = randomBytes(12);
  const cipher = createCipheriv("aes-256-gcm", key, iv);
  cipher.setAAD(Buffer.from(context, "utf8"));
  const data = Buffer.concat([cipher.update(plain, "utf8"), cipher.final()]);
  const tag = cipher.getAuthTag();
  return [VERSION, iv, tag, data]
    .map((part) => (typeof part === "string" ? part : part.toString("base64url")))
    .join(".");
}

export function openSecret(sealed: string, context: string, key: Buffer = encryptionKey()): string {
  const [version, iv, tag, data] = sealed.split(".");
  if (version !== VERSION || !iv || !tag || !data) throw new Error("unknown secret format");
  const decipher = createDecipheriv("aes-256-gcm", key, Buffer.from(iv, "base64url"));
  decipher.setAAD(Buffer.from(context, "utf8"));
  decipher.setAuthTag(Buffer.from(tag, "base64url"));
  return Buffer.concat([
    decipher.update(Buffer.from(data, "base64url")),
    decipher.final(),
  ]).toString("utf8");
}

export const apiKeyContext = (schoolId: string) => `${schoolId}:sms_api_key`;
export const webhookContext = (schoolId: string) => `${schoolId}:sms_webhook_secret`;

/** Constant-time compare of two strings of any length (the cron routes use it too, D-158). */
export { sameSecret } from "@/lib/cron-auth";
