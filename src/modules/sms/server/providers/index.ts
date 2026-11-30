import { apiKeyContext, openSecret } from "../secret-box";
import { createHttpProvider } from "./http";
import { createMockProvider } from "./mock";
import type { SmsProvider } from "./types";

/** A school's provider config as the worker claim returns it (service role only). */
export type ProviderRow = {
  provider: "none" | "mock" | "http";
  sender_id: string | null;
  api_url: string | null;
  http_method: "POST" | "GET";
  content_type: "json" | "form";
  headers_template: string | null;
  body_template: string | null;
  id_path: string | null;
  api_key_enc: string | null;
};

export type BuiltProvider =
  { provider: SmsProvider; error?: never } | { provider?: never; error: string };

/** The adapter for one school; the key is opened only here, in memory, for this run. */
export function buildProvider(
  schoolId: string,
  row: ProviderRow,
  fetchImpl: typeof fetch = fetch,
): BuiltProvider {
  if (row.provider === "mock") return { provider: createMockProvider() };
  if (row.provider !== "http" || !row.api_url)
    return { error: "SMS is not set up for this school." };
  let key: string | null = null;
  if (row.api_key_enc) {
    try {
      key = openSecret(row.api_key_enc, apiKeyContext(schoolId));
    } catch {
      return { error: "The saved SMS key could not be read on this server. Save the key again." };
    }
  }
  return {
    provider: createHttpProvider(
      {
        apiUrl: row.api_url,
        method: row.http_method,
        contentType: row.content_type,
        headersTemplate: row.headers_template,
        bodyTemplate: row.body_template,
        idPath: row.id_path,
        senderId: row.sender_id,
      },
      key,
      fetchImpl,
    ),
  };
}

export type { SmsProvider } from "./types";
