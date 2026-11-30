// Form drafts in sessionStorage (D-069): restored after a failed submit or reload,
// cleared on success, gone when the tab closes. Excluded fields (passwords and
// anything sensitive) are never written.

const PREFIX = "sf-draft:";

type DraftStorage = Pick<Storage, "getItem" | "setItem" | "removeItem">;
export type DraftValues = Record<string, string>;

export const draftKey = (formId: string) => `${PREFIX}${formId}`;

export function saveDraft(
  storage: DraftStorage,
  formId: string,
  values: DraftValues,
  exclude: readonly string[] = [],
): void {
  const kept = Object.fromEntries(
    Object.entries(values).filter(([field, value]) => !exclude.includes(field) && value !== ""),
  );
  try {
    if (Object.keys(kept).length === 0) storage.removeItem(draftKey(formId));
    else storage.setItem(draftKey(formId), JSON.stringify(kept));
  } catch {
    // Storage full or blocked (private mode): drafts are a convenience only.
  }
}

/** Returns only string fields that exist in `fields`, or null when there is no draft. */
export function loadDraft(
  storage: DraftStorage,
  formId: string,
  fields: readonly string[],
): DraftValues | null {
  try {
    const raw = storage.getItem(draftKey(formId));
    if (!raw) return null;
    const parsed: unknown = JSON.parse(raw);
    if (typeof parsed !== "object" || parsed === null) return null;
    const values = Object.fromEntries(
      Object.entries(parsed).filter(
        ([field, value]) => fields.includes(field) && typeof value === "string",
      ),
    ) as DraftValues;
    return Object.keys(values).length > 0 ? values : null;
  } catch {
    return null;
  }
}

export function clearDraft(storage: DraftStorage, formId: string): void {
  try {
    storage.removeItem(draftKey(formId));
  } catch {
    // Ignore blocked storage.
  }
}
