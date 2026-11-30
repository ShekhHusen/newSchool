import { isSafeProviderUrl } from "../../schemas";
import type { SendInput, SendResult, SmsProvider } from "./types";

/**
 * Generic configurable HTTP adapter: URL, method, headers and body templates with
 * {to} {to_intl} {text} {sender} {api_key} {ref}. Values are escaped for where they go
 * (JSON string, form / URL encoding, header line). The API key never appears in an error,
 * a log line or the stored error text: every answer is passed through `redact()`.
 */
export type HttpProviderConfig = {
  apiUrl: string;
  method: "POST" | "GET";
  contentType: "json" | "form";
  headersTemplate: string | null;
  bodyTemplate: string | null;
  idPath: string | null;
  senderId: string | null;
};

type Values = Record<"to" | "to_intl" | "text" | "sender" | "api_key" | "ref", string>;
type Escape = (value: string) => string;

const PLACEHOLDER = /\{(to_intl|to|text|sender|api_key|ref)\}/g;
const TIMEOUT_MS = 10_000;

const jsonEscape: Escape = (value) => JSON.stringify(value).slice(1, -1);
const urlEscape: Escape = (value) => encodeURIComponent(value);
const headerEscape: Escape = (value) => value.replace(/[\r\n]/g, "");

export function fillTemplate(template: string, values: Values, escape: Escape): string {
  return template.replace(PLACEHOLDER, (_match, key: keyof Values) => escape(values[key]));
}

/** Removes the key (plain, URL-encoded and JSON-escaped forms) from any text. */
export function redact(text: string, secret: string | null): string {
  if (!secret) return text;
  return [secret, encodeURIComponent(secret), jsonEscape(secret)].reduce(
    (out, form) => (form ? out.split(form).join("[hidden]") : out),
    text,
  );
}

function pick(body: string, path: string | null): string | null {
  if (!path) return null;
  try {
    let node: unknown = JSON.parse(body);
    for (const part of path.split(".")) {
      if (typeof node !== "object" || node === null) return null;
      node = (node as Record<string, unknown>)[part];
    }
    return typeof node === "string" || typeof node === "number" ? String(node).slice(0, 200) : null;
  } catch {
    return null;
  }
}

function buildRequest(config: HttpProviderConfig, values: Values) {
  const url = fillTemplate(config.apiUrl, values, urlEscape);
  const headers: Record<string, string> = {};
  if (config.headersTemplate) {
    const parsed = JSON.parse(config.headersTemplate) as Record<string, string>;
    for (const [name, value] of Object.entries(parsed)) {
      headers[headerEscape(name)] = fillTemplate(value, values, headerEscape);
    }
  }
  let body: string | undefined;
  if (config.method === "POST" && config.bodyTemplate) {
    const json = config.contentType === "json";
    body = fillTemplate(config.bodyTemplate, values, json ? jsonEscape : urlEscape);
    headers["Content-Type"] ??= json ? "application/json" : "application/x-www-form-urlencoded";
  }
  return { url, init: { method: config.method, headers, body } };
}

export function createHttpProvider(
  config: HttpProviderConfig,
  apiKey: string | null,
  fetchImpl: typeof fetch = fetch,
): SmsProvider {
  const fail = (error: string, retry: boolean): SendResult => ({
    ok: false,
    error: redact(error, apiKey).slice(0, 500),
    retry,
  });

  return {
    async send(message: SendInput): Promise<SendResult> {
      const values: Values = {
        to: message.to,
        to_intl: `977${message.to}`,
        text: message.text,
        sender: config.senderId ?? "",
        api_key: apiKey ?? "",
        ref: message.ref,
      };
      let request: ReturnType<typeof buildRequest>;
      try {
        request = buildRequest(config, values);
      } catch {
        return fail("The headers template is not valid JSON.", false);
      }
      if (!isSafeProviderUrl(request.url)) return fail("The provider URL is not allowed.", false);
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), TIMEOUT_MS);
      try {
        const response = await fetchImpl(request.url, {
          ...request.init,
          signal: controller.signal,
          redirect: "error",
        });
        const text = (await response.text().catch(() => "")).slice(0, 2000);
        if (response.ok) {
          const id = pick(text, config.idPath);
          return { ok: true, providerId: id === null ? null : redact(id, apiKey) };
        }
        const retry = response.status === 429 || response.status >= 500;
        return fail(`Provider answered HTTP ${response.status}: ${text.slice(0, 200)}`, retry);
      } catch (cause) {
        const timedOut = cause instanceof Error && cause.name === "AbortError";
        return fail(
          timedOut ? "The provider did not answer in 10 seconds." : "Could not reach the provider.",
          true,
        );
      } finally {
        clearTimeout(timer);
      }
    },
  };
}
