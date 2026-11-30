"use client";

import { useCallback, useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";
import type { ScreenConfig } from "@/modules/form-config/field-config";

/** Loads GET /api/v1/form-config/:screen; `replace` takes the PUT answer after Configure. */
export function useFormConfig(screen: string) {
  const [config, setConfig] = useState<ScreenConfig | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: ScreenConfig }>(`/api/v1/form-config/${screen}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setConfig(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [screen, attempt]);

  const reload = useCallback(() => setAttempt((value) => value + 1), []);
  return { config, status, reload, replace: setConfig };
}
