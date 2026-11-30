"use client";

import { useCallback, useRef } from "react";
import { newIdempotencyKey } from "@/lib/api-fetch";
import { nextRequestId, type RequestIdState } from "@/lib/request-id";

/**
 * D-147 (double click): a request id made when the form opens. The server keeps (school,
 * request id) unique, so a second click or a retry of the same Save returns the first row.
 * - `idFor(values)`: the id to send; the same values again keep it, changed values (the user
 *   edited the form after a failed or lost answer) get a new one.
 * - `renew()`: after a successful save, so the next entry is a new row.
 * - `guard(save)`: runs the save only when no other save of this form is still pending.
 */
export function useRequestId() {
  const state = useRef<RequestIdState>({ id: newIdempotencyKey(), values: null });
  const pending = useRef(false);
  const idFor = useCallback((values: unknown) => {
    state.current = nextRequestId(state.current, values, newIdempotencyKey);
    return state.current.id;
  }, []);
  const renew = useCallback(() => {
    state.current = { id: newIdempotencyKey(), values: null };
  }, []);
  const guard = useCallback(async (save: () => Promise<void>) => {
    if (pending.current) return;
    pending.current = true;
    try {
      await save();
    } finally {
      pending.current = false;
    }
  }, []);
  return { idFor, renew, guard };
}
