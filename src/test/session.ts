// Test helper (D-161): the session state the guard sees in Vitest (see src/test/setup.ts).
type State = { startedAt?: string; lastSeenAt?: string; prefetch: boolean };
const holder = globalThis as unknown as {
  __sfTestSession?: { state: State | null; touched: number; cleared: number };
};

export const testSession = {
  /** null = a fresh session (started and seen now). */
  set(state: State | null) {
    holder.__sfTestSession!.state = state;
  },
  reset() {
    holder.__sfTestSession = { state: null, touched: 0, cleared: 0 };
  },
  get touched() {
    return holder.__sfTestSession!.touched;
  },
  get cleared() {
    return holder.__sfTestSession!.cleared;
  },
};
