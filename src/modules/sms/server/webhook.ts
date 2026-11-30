import { createHmac, timingSafeEqual } from "node:crypto";

/*
 * Delivery reports (D-016): the provider (or a small relay) signs each report with the
 * school's webhook secret: X-SMS-Timestamp = unix seconds, X-SMS-Signature = hex
 * HMAC-SHA256 of "<timestamp>.<raw body>". A report older or newer than 5 minutes is a
 * replay and refused; the database moves a status only forward, so an old report that
 * is still inside the window can never downgrade a message.
 */
export const WEBHOOK_WINDOW_SECONDS = 300;
export const TIMESTAMP_HEADER = "x-sms-timestamp";
export const SIGNATURE_HEADER = "x-sms-signature";

export function signWebhook(secret: string, timestamp: string, body: string): string {
  return createHmac("sha256", secret).update(`${timestamp}.${body}`).digest("hex");
}

export type WebhookCheck = "ok" | "bad_signature" | "stale";

export function verifyWebhook(input: {
  secret: string;
  timestamp: string | null;
  signature: string | null;
  body: string;
  nowSeconds: number;
}): WebhookCheck {
  const { secret, timestamp, body, nowSeconds } = input;
  const signature =
    input.signature
      ?.replace(/^sha256=/, "")
      .trim()
      .toLowerCase() ?? "";
  if (!timestamp || !/^\d{9,11}$/.test(timestamp) || !/^[0-9a-f]{64}$/.test(signature)) {
    return "bad_signature";
  }
  const expected = Buffer.from(signWebhook(secret, timestamp, body), "hex");
  if (!timingSafeEqual(expected, Buffer.from(signature, "hex"))) return "bad_signature";
  if (Math.abs(nowSeconds - Number(timestamp)) > WEBHOOK_WINDOW_SECONDS) return "stale";
  return "ok";
}
