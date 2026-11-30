import type { PublicSmsSettings, SettingsBody } from "../schemas";
import { isDevelopment } from "@/lib/dev-only";
import { apiKeyContext, encryptionReady, sealSecret } from "./secret-box";

/** sms_settings_public() as the database returns it (no key, no secret). */
export type SettingsRow = {
  provider: PublicSmsSettings["provider"];
  enabled: boolean;
  sender_id: string | null;
  api_url: string | null;
  http_method: "POST" | "GET";
  content_type: "json" | "form";
  headers_template: string | null;
  body_template: string | null;
  id_path: string | null;
  key_saved: boolean;
  key_last2: string | null;
  key_updated_at: string | null;
  webhook_id: string | null;
  webhook_secret_saved: boolean;
  daily_cap: number;
  minute_cap: number;
  queued_today: number;
};

/**
 * The one shape the settings API answers. Fields are copied one by one, so nothing else
 * from the row (now or later) can reach the browser; the key is shown as "Key saved" and
 * at most its last 2 characters.
 */
export function publicSettings(
  row: SettingsRow,
  allowMock: boolean = isDevelopment(),
): PublicSmsSettings {
  const mockBlocked = row.provider === "mock" && !allowMock;
  return {
    provider: row.provider,
    enabled: row.enabled && !mockBlocked,
    mockBlocked,
    senderId: row.sender_id,
    apiUrl: row.api_url,
    httpMethod: row.http_method,
    contentType: row.content_type,
    headersTemplate: row.headers_template,
    bodyTemplate: row.body_template,
    idPath: row.id_path,
    keySaved: row.key_saved,
    keyHint: row.key_saved && row.key_last2 ? `••${row.key_last2.slice(-2)}` : null,
    keyUpdatedAt: row.key_updated_at,
    webhookPath: row.webhook_id ? `/api/v1/webhooks/sms/${row.webhook_id}` : "",
    webhookSecretSaved: row.webhook_secret_saved,
    dailyCap: row.daily_cap,
    minuteCap: row.minute_cap,
    queuedToday: row.queued_today,
    encryptionReady: encryptionReady(),
  };
}

/**
 * Arguments of sms_settings_save(): the plain key is encrypted here and only the sealed
 * value and its last 2 characters go to the database.
 */
export function saveArgs(
  body: SettingsBody,
  actor: { userId: string; schoolId: string; ip: string },
) {
  const keyAction = body.apiKey ? "set" : body.clearKey ? "clear" : "keep";
  return {
    p_actor: actor.userId,
    p_settings: {
      provider: body.provider,
      sender_id: body.senderId ?? null,
      // Kept for later when another provider is chosen; only an https address is stored.
      api_url: body.apiUrl?.startsWith("https://") ? body.apiUrl : null,
      http_method: body.httpMethod,
      content_type: body.contentType,
      headers_template: body.headersTemplate ?? null,
      body_template: body.bodyTemplate ?? null,
      id_path: body.idPath ?? null,
      daily_cap: body.dailyCap,
      minute_cap: body.minuteCap,
    },
    p_key_action: keyAction,
    p_api_key_enc: body.apiKey ? sealSecret(body.apiKey, apiKeyContext(actor.schoolId)) : null,
    p_api_key_last2: body.apiKey ? body.apiKey.slice(-2) : null,
    p_ip: actor.ip,
  };
}
