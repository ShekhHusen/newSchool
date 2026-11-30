"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";

export type HostelOption = { id: string; name: string; hostel_type: string };

/** The hostels the user may read (at most 100; a school has a handful). */
export function useHostelOptions(version = 0) {
  const [hostels, setHostels] = useState<HostelOption[]>([]);
  useEffect(() => {
    apiFetch<{ data: { rows: HostelOption[] } }>("/api/v1/hostels?pageSize=100")
      .then((body) => setHostels(body.data.rows))
      .catch(() => setHostels([]));
  }, [version]);
  return hostels;
}
