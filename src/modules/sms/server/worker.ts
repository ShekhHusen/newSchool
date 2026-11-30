import { isDevelopment } from "@/lib/dev-only";
import { buildProvider, type BuiltProvider, type ProviderRow } from "./providers";
import { createMockProvider } from "./providers/mock";
import { write } from "./db";

/*
 * Outbound queue worker (D-016): claim due messages (the database applies each school's
 * per-minute and daily caps and leases each row so two runs never send it twice), send
 * each through the school's adapter, store the answer (sent, retry with backoff, failed),
 * then ask providers that support it for the delivery status. Logs counts only.
 */
type Claimed = { id: string; school_id: string; recipient: string; body: string; attempts: number };
type Claim = { messages: Claimed[]; providers: Record<string, ProviderRow> };
type Polled = { id: string; school_id: string; provider_message_id: string; provider: string };

export type WorkerSummary = {
  claimed: number;
  sent: number;
  retry: number;
  failed: number;
  delivered: number;
  /** Claimed but given back unsent because the run reached its time limit (D-158). */
  released: number;
};

/**
 * D-158: a run starts no new send after this long. Claims hold a 2-minute lease and one
 * send takes at most 10 s (HTTP timeout), so a row is always finished or given back
 * before its lease ends, and an overlapping run (every-minute cron + fallback) never
 * sends it a second time.
 */
export const WORKER_DEADLINE_MS = 60_000;

export type WorkerDeps = {
  call: <T>(fn: string, args: Record<string, unknown>) => Promise<T>;
  fetchImpl?: typeof fetch;
  /** Keep what the mock "sent" in the mock outbox (development only, T5.3). */
  mockOutbox?: boolean;
  /** D-132: false on the live app, where a Mock provider never "sends" (message failed). */
  allowMock?: boolean;
  /** Clock for the time limit (tests). */
  now?: () => number;
};

/** Stored as the error of a message the live app refused to "send" with the Mock provider. */
export const MOCK_REFUSED_ERROR =
  "The Mock provider is not used on the live app; nothing was sent.";

const defaultDeps: WorkerDeps = {
  call: write,
  mockOutbox: isDevelopment(),
  allowMock: isDevelopment(),
};

type Adapter = BuiltProvider & { final?: boolean };

function adapterFor(school: string, row: ProviderRow | undefined, deps: WorkerDeps): Adapter {
  if (!row) return { error: "SMS is not set up." };
  // D-132: rows queued with Mock (e.g. before the switch to production) fail, never retry.
  if (row.provider === "mock" && deps.allowMock === false) {
    return { error: MOCK_REFUSED_ERROR, final: true };
  }
  return buildProvider(school, row, deps.fetchImpl);
}

async function sendClaimed(claim: Claim, deps: WorkerDeps, summary: WorkerSummary, stopAt: number) {
  const now = deps.now ?? Date.now;
  const built = new Map<string, Adapter>();
  for (const [index, message] of claim.messages.entries()) {
    if (now() >= stopAt) {
      const rest = claim.messages.slice(index).map((item) => item.id);
      summary.released = await deps.call<number>("sms_worker_release", { p_ids: rest });
      return;
    }
    let adapter = built.get(message.school_id);
    if (!adapter) {
      adapter = adapterFor(message.school_id, claim.providers[message.school_id], deps);
      built.set(message.school_id, adapter);
    }
    const result = adapter.provider
      ? await adapter.provider
          .send({ to: message.recipient, text: message.body, ref: message.id })
          .catch(() => ({ ok: false as const, error: "The provider adapter failed.", retry: true }))
      : { ok: false as const, error: adapter.error, retry: !adapter.final };
    const outcome = await deps.call<string>("sms_worker_result", {
      p_id: message.id,
      p_ok: result.ok,
      p_provider_id: result.ok ? result.providerId : null,
      p_error: result.ok ? null : result.error,
      p_retry: result.ok ? false : result.retry,
    });
    if (
      outcome === "sent" &&
      deps.mockOutbox &&
      claim.providers[message.school_id]?.provider === "mock"
    ) {
      await deps.call("sms_mock_outbox_add", {
        p_school: message.school_id,
        p_to: message.recipient,
        p_body: message.body,
      });
    }
    if (outcome === "sent") summary.sent += 1;
    else if (outcome === "retry") summary.retry += 1;
    else if (outcome === "failed") summary.failed += 1;
  }
}

async function pollStatuses(school: string | null, deps: WorkerDeps, summary: WorkerSummary) {
  if (deps.allowMock === false) return; // only the Mock reports delivery here (D-132)
  const rows = await deps.call<Polled[]>("sms_worker_poll_list", { p_school: school, p_limit: 50 });
  const mock = createMockProvider();
  for (const row of rows) {
    if (row.provider !== "mock" || !mock.status) continue;
    const status = await mock.status(row.provider_message_id);
    if (status !== "delivered" && status !== "failed") continue;
    const outcome = await deps.call<string>("sms_status_report", {
      p_school: row.school_id,
      p_ref: row.provider_message_id,
      p_status: status,
      p_error: null,
    });
    if (outcome === "updated" && status === "delivered") summary.delivered += 1;
  }
}

/** One worker run; `school` limits it to one school (the Owner's "Process now"). */
export async function runSmsWorker(
  options: { school?: string | null; limit?: number; deadlineMs?: number } = {},
  deps: WorkerDeps = defaultDeps,
): Promise<WorkerSummary> {
  const school = options.school ?? null;
  const stopAt = (deps.now ?? Date.now)() + (options.deadlineMs ?? WORKER_DEADLINE_MS);
  const summary: WorkerSummary = {
    claimed: 0,
    sent: 0,
    retry: 0,
    failed: 0,
    delivered: 0,
    released: 0,
  };
  // Portal codes not sent within 5 minutes are useless: failed, text removed (T5.3).
  await deps.call<number>("sms_otp_expire", {});
  // Status first, so a message sent in this run is reported delivered on the next one.
  await pollStatuses(school, deps, summary);
  const claim = await deps.call<Claim>("sms_worker_claim", {
    p_school: school,
    p_limit: options.limit ?? 50,
  });
  summary.claimed = claim.messages.length;
  await sendClaimed(claim, deps, summary, stopAt);
  console.info(
    `sms worker: claimed ${summary.claimed}, sent ${summary.sent}, retry ${summary.retry}, failed ${summary.failed}, delivered ${summary.delivered}, released ${summary.released}`,
  );
  return summary;
}
