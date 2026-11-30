// Resilient request wrapper for an unstable connection (ARCHITECTURE §14, D-022, D-068).
// - timeout (15 s by default)
// - automatic retry with backoff, only for GET/HEAD and requests that carry an
//   Idempotency-Key, and only for network failures, timeouts and 502/503/504
// - money actions get one Idempotency-Key that is reused on every retry
// - errors become ApiError with a plain-language message

export type ApiErrorCode =
  | "OFFLINE"
  | "TIMEOUT"
  | "NETWORK"
  | "UNAUTHENTICATED"
  | "FORBIDDEN"
  | "NOT_FOUND"
  | "CONFLICT"
  | "VALIDATION_ERROR"
  | "RATE_LIMITED"
  | "INTERNAL";

const PLAIN_MESSAGES: Record<ApiErrorCode, string> = {
  OFFLINE: "No internet. Nothing was recorded.",
  TIMEOUT: "The server took too long. Your data is kept. Try again.",
  NETWORK: "Could not reach the server. Your data is kept. Try again.",
  UNAUTHENTICATED: "Your session has ended. Sign in again.",
  FORBIDDEN: "You do not have permission for this.",
  NOT_FOUND: "This item was not found.",
  CONFLICT: "This could not be saved because something changed. Refresh and try again.",
  VALIDATION_ERROR: "Some values are not valid.",
  RATE_LIMITED: "Too many attempts. Wait a moment and try again.",
  INTERNAL: "Could not save. Your data is kept. Try again.",
};

export class ApiError extends Error {
  constructor(
    readonly code: ApiErrorCode,
    message: string,
    readonly status: number | null = null,
    readonly details: { path: string; issue: string }[] = [],
  ) {
    super(message);
    this.name = "ApiError";
  }
}

export type ApiFetchOptions = Omit<RequestInit, "body"> & {
  /** JSON body; sent with Content-Type application/json. */
  json?: unknown;
  /** A money action (D-024): adds an Idempotency-Key and allows safe retries. */
  money?: boolean;
  /** Reuse a key across user-initiated retries of the same action. */
  idempotencyKey?: string;
  timeoutMs?: number;
  /** Extra attempts after the first (default 2). */
  retries?: number;
  /** Backoff before attempt n+1 (default 500 ms, then 1500 ms). */
  backoffMs?: (attempt: number) => number;
};

const DEFAULT_TIMEOUT_MS = 15_000;
const DEFAULT_RETRIES = 2;
const RETRY_STATUSES = new Set([502, 503, 504]);
const defaultBackoff = (attempt: number) => (attempt === 0 ? 500 : 1500);

/** A UUID v4; uses crypto.randomUUID when available (Chrome 92+, secure pages). */
export function newIdempotencyKey(): string {
  if (typeof crypto.randomUUID === "function") return crypto.randomUUID();
  const bytes = crypto.getRandomValues(new Uint8Array(16));
  bytes[6] = ((bytes[6] ?? 0) & 0x0f) | 0x40;
  bytes[8] = ((bytes[8] ?? 0) & 0x3f) | 0x80;
  const hex = Array.from(bytes, (byte) => byte.toString(16).padStart(2, "0")).join("");
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20)}`;
}

/** Server time seen on an API answer: its Date header and when the request left / came back. */
export type ServerClockSample = { serverDate: string | null; sentAt: number; receivedAt: number };
type ServerClockListener = (sample: ServerClockSample) => void;
const serverClockListeners = new Set<ServerClockListener>();

/**
 * D-148: listen to the Date header of every API answer (the offline queue warns when the
 * device clock is far off). Returns the unsubscribe function.
 */
export function watchServerClock(listener: ServerClockListener): () => void {
  serverClockListeners.add(listener);
  return () => {
    serverClockListeners.delete(listener);
  };
}

function reportServerClock(response: Response, sentAt: number) {
  if (serverClockListeners.size === 0) return;
  const sample = { serverDate: response.headers.get("Date"), sentAt, receivedAt: Date.now() };
  serverClockListeners.forEach((listener) => {
    try {
      listener(sample);
    } catch {
      // A listener never breaks a request.
    }
  });
}

function isOffline(): boolean {
  return typeof navigator !== "undefined" && navigator.onLine === false;
}

const sleep = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

async function toApiError(response: Response): Promise<ApiError> {
  let body: { error?: { code?: string; message?: string; details?: ApiError["details"] } } = {};
  try {
    body = await response.json();
  } catch {
    // Not JSON (proxy error page): fall back to the status.
  }
  const code = (body.error?.code ??
    (response.status >= 500 ? "INTERNAL" : "VALIDATION_ERROR")) as ApiErrorCode;
  const known = code in PLAIN_MESSAGES ? code : "INTERNAL";
  // Server messages are written for users (API.md); 5xx details stay hidden.
  const message =
    response.status < 500 && body.error?.message ? body.error.message : PLAIN_MESSAGES[known];
  return new ApiError(known, message, response.status, body.error?.details ?? []);
}

/**
 * fetch with timeout, safe retry and plain errors. Resolves to the parsed JSON body.
 * Throws ApiError. A failed money action never retries without its Idempotency-Key.
 */
export async function apiFetch<T>(url: string, options: ApiFetchOptions = {}): Promise<T> {
  const {
    json,
    money = false,
    idempotencyKey,
    timeoutMs = DEFAULT_TIMEOUT_MS,
    retries = DEFAULT_RETRIES,
    backoffMs = defaultBackoff,
    headers: extraHeaders,
    signal: callerSignal,
    ...init
  } = options;
  const method = (init.method ?? (json === undefined ? "GET" : "POST")).toUpperCase();

  if (isOffline()) throw new ApiError("OFFLINE", PLAIN_MESSAGES.OFFLINE);

  const headers = new Headers(extraHeaders);
  if (json !== undefined) headers.set("Content-Type", "application/json");
  const key = idempotencyKey ?? (money ? newIdempotencyKey() : undefined);
  if (key) headers.set("Idempotency-Key", key);
  const retryable = method === "GET" || method === "HEAD" || Boolean(key);
  const attempts = retryable ? retries + 1 : 1;

  let lastError: ApiError = new ApiError("NETWORK", PLAIN_MESSAGES.NETWORK);
  for (let attempt = 0; attempt < attempts; attempt++) {
    if (attempt > 0) await sleep(backoffMs(attempt - 1));
    if (isOffline()) throw new ApiError("OFFLINE", PLAIN_MESSAGES.OFFLINE);

    const controller = new AbortController();
    const timer = setTimeout(() => controller.abort(), timeoutMs);
    const onCallerAbort = () => controller.abort();
    callerSignal?.addEventListener("abort", onCallerAbort);
    try {
      const sentAt = Date.now();
      const response = await fetch(url, {
        ...init,
        method,
        headers,
        body: json === undefined ? undefined : JSON.stringify(json),
        signal: controller.signal,
      });
      reportServerClock(response, sentAt);
      if (response.ok) return (await response.json()) as T;
      lastError = await toApiError(response);
      if (!RETRY_STATUSES.has(response.status)) throw lastError;
    } catch (cause) {
      if (cause instanceof ApiError && !RETRY_STATUSES.has(cause.status ?? 0)) throw cause;
      if (callerSignal?.aborted) throw cause;
      if (!(cause instanceof ApiError)) {
        lastError = controller.signal.aborted
          ? new ApiError("TIMEOUT", PLAIN_MESSAGES.TIMEOUT)
          : new ApiError("NETWORK", PLAIN_MESSAGES.NETWORK);
      }
    } finally {
      clearTimeout(timer);
      callerSignal?.removeEventListener("abort", onCallerAbort);
    }
  }
  throw lastError;
}
