"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { clearDraft, loadDraft, saveDraft, type DraftValues } from "@/lib/form-draft";

const SAVE_DELAY_MS = 400;

/**
 * Form values that survive a failed submit or a reload (D-069). Call `clear()`
 * after the server confirms the save. `exclude` fields are never stored.
 */
export function useFormDraft<T extends DraftValues>(
  formId: string,
  initial: T,
  exclude: readonly (keyof T & string)[] = [],
) {
  const [values, setValues] = useState<T>(initial);
  const [restored, setRestored] = useState(false);
  const [savedLocally, setSavedLocally] = useState(false);
  const loaded = useRef(false);
  // The caller's blank form, field list and exclusions are fixed for the form's life.
  const blank = useRef(initial);
  const fields = useRef(Object.keys(initial));
  const excluded = useRef(exclude);

  // Read after mount so server and first client render match.
  useEffect(() => {
    const draft = loadDraft(window.sessionStorage, formId, fields.current);
    if (draft) {
      setValues((current) => ({ ...current, ...draft }));
      setRestored(true);
    }
    loaded.current = true;
  }, [formId]);

  useEffect(() => {
    if (!loaded.current) return;
    const timer = window.setTimeout(() => {
      saveDraft(window.sessionStorage, formId, values, excluded.current);
      setSavedLocally(
        Object.entries(values).some(
          ([field, value]) => value !== "" && !excluded.current.includes(field),
        ),
      );
    }, SAVE_DELAY_MS);
    return () => window.clearTimeout(timer);
  }, [formId, values]);

  const setField = useCallback((field: keyof T, value: string) => {
    setValues((current) => ({ ...current, [field]: value }));
  }, []);

  const clear = useCallback(() => {
    clearDraft(window.sessionStorage, formId);
    setValues(blank.current);
    setRestored(false);
    setSavedLocally(false);
  }, [formId]);

  return { values, setField, setValues, clear, restored, savedLocally };
}
