/**
 * D-147 (double click): the request id rule, pure so it is unit-tested.
 * The id is made when the form opens (`values` null = not sent yet). The first save binds it
 * to the values sent; the same values again keep it (a double click or a retry after a lost
 * answer returns the first row); different values get a new id (a new entry).
 */
export type RequestIdState = { id: string; values: string | null };

export function nextRequestId(
  state: RequestIdState,
  values: unknown,
  makeId: () => string,
): RequestIdState {
  const key = JSON.stringify(values);
  if (state.values === null) return { id: state.id, values: key };
  if (state.values === key) return state;
  return { id: makeId(), values: key };
}
