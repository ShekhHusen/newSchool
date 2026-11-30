"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";
import type { AttendanceSection } from "@/modules/attendance/schemas";

/** Sections the user may open (office all; a Teacher the classes they teach). */
export function useSections() {
  const [sections, setSections] = useState<AttendanceSection[]>([]);
  useEffect(() => {
    apiFetch<{ data: { rows: AttendanceSection[] } }>("/api/v1/attendance/sections")
      .then((body) => setSections(body.data.rows))
      .catch(() => setSections([]));
  }, []);
  return sections;
}
