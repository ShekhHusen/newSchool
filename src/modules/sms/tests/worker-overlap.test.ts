import { describe, expect, it } from "vitest";
import { runSmsWorker, WORKER_DEADLINE_MS, type WorkerDeps } from "../server/worker";

/*
 * D-158: two worker runs at once (Vercel Cron every minute + the GitHub fallback) must send
 * each SMS once. The fake queue has the database's rules: a claim takes only queued rows
 * whose lease has ended (FOR UPDATE SKIP LOCKED + 2-minute lease); a result for a row no
 * longer queued is ignored; release gives a row back. Each provider send is counted.
 */
type Row = { id: string; status: "queued" | "sent"; lockedUntil: number; attempts: number };
const LEASE_MS = 120_000;

function fakeQueue(count: number, sendMs: number) {
  let clock = 0;
  const rows: Row[] = Array.from({ length: count }, (_, i) => ({
    id: `m${i + 1}`,
    status: "queued",
    lockedUntil: 0,
    attempts: 0,
  }));
  const sends: string[] = [];
  const onTick: Array<(now: number) => void> = [];

  const call: WorkerDeps["call"] = async <T>(fn: string, args: Record<string, unknown>) => {
    await Promise.resolve(); // let the other run interleave
    if (fn === "sms_worker_claim") {
      const free = rows.filter((r) => r.status === "queued" && r.lockedUntil <= clock);
      const take = free.slice(0, Number(args.p_limit ?? 50));
      for (const row of take) {
        row.lockedUntil = clock + LEASE_MS;
        row.attempts += 1;
      }
      return {
        messages: take.map((r) => ({
          id: r.id,
          school_id: "s1",
          recipient: "9801111001",
          body: "OTP",
          attempts: r.attempts,
        })),
        providers: { s1: { provider: "mock" } },
      } as T;
    }
    if (fn === "sms_worker_result") {
      // The provider was called just before this: count it, then time passes.
      sends.push(String(args.p_id));
      clock += sendMs;
      onTick.forEach((tick) => tick(clock));
      const row = rows.find((r) => r.id === args.p_id)!;
      if (row.status !== "queued") return "ignored" as T;
      row.status = "sent";
      row.lockedUntil = 0;
      return "sent" as T;
    }
    if (fn === "sms_worker_release") {
      const ids = args.p_ids as string[];
      let n = 0;
      for (const row of rows) {
        if (ids.includes(row.id) && row.status === "queued" && row.lockedUntil > clock) {
          row.lockedUntil = 0;
          row.attempts -= 1;
          n += 1;
        }
      }
      return n as T;
    }
    if (fn === "sms_worker_poll_list") return [] as T;
    return 0 as T;
  };
  const deps: WorkerDeps = { call, allowMock: true, mockOutbox: false, now: () => clock };
  return { deps, rows, sends, onTick, setClock: (ms: number) => (clock = ms), now: () => clock };
}

const once = (sends: string[]) => new Set(sends).size === sends.length;

describe("two worker runs at once (D-158)", () => {
  it("started together: every SMS is sent exactly once", async () => {
    const q = fakeQueue(30, 1_000);
    const [a, b] = await Promise.all([runSmsWorker({}, q.deps), runSmsWorker({}, q.deps)]);
    expect(q.sends).toHaveLength(30);
    expect(once(q.sends)).toBe(true);
    expect(a.claimed + b.claimed).toBe(30);
    expect(q.rows.every((r) => r.status === "sent")).toBe(true);
  });

  it("a slow run stops at the time limit and gives the rest back; the next run sends them once", async () => {
    const q = fakeQueue(20, 15_000); // 15 s per send: 20 sends would take 5 minutes
    let second: Promise<unknown> | null = null;
    // The next minute's cron starts while the first run is still busy.
    q.onTick.push((now) => {
      if (!second && now >= 60_000) second = runSmsWorker({}, q.deps);
    });
    const first = await runSmsWorker({}, q.deps);
    await second;
    expect(first.released).toBeGreaterThan(0);
    expect(first.sent).toBeLessThanOrEqual(Math.ceil(WORKER_DEADLINE_MS / 15_000) + 1);
    expect(once(q.sends)).toBe(true);
    // Whatever is not sent yet is queued and free for the next runs, never sent twice.
    for (let run = 0; run < 10 && q.rows.some((r) => r.status === "queued"); run++) {
      q.setClock(q.now() + LEASE_MS); // later minutes; every lease has ended
      await runSmsWorker({}, q.deps);
    }
    expect(q.rows.every((r) => r.status === "sent")).toBe(true);
    expect(q.sends).toHaveLength(20);
    expect(once(q.sends)).toBe(true);
    expect(q.rows.every((r) => r.attempts === 1)).toBe(true);
  });

  it("without the time limit the same timing sends some SMS twice (why the limit exists)", async () => {
    const q = fakeQueue(20, 15_000);
    let second: Promise<unknown> | null = null;
    q.onTick.push((now) => {
      // After the 2-minute lease of the first claim has ended.
      if (!second && now >= LEASE_MS + 5_000)
        second = runSmsWorker({ deadlineMs: 10 * 60_000 }, q.deps);
    });
    await runSmsWorker({ deadlineMs: 10 * 60_000 }, q.deps);
    await second;
    expect(once(q.sends)).toBe(false);
  });

  it("the time limit leaves room inside the lease for the last send (10 s HTTP timeout)", () => {
    expect(WORKER_DEADLINE_MS + 10_000).toBeLessThan(LEASE_MS);
  });
});
