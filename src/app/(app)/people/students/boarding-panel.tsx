"use client";

import { useEffect, useState } from "react";
import { apiFetch } from "@/lib/api-fetch";
import { currentMess, currentStay } from "@/modules/hostel/boarding-summary";
import type { StudentHostel } from "@/modules/hostel/schemas";
import type { MessStay } from "@/modules/mess/schemas";

/**
 * D-149 (B5): read-only "Hostel and mess" on the student form and detail view, for the office
 * (Owner, Manager, Accountant) only — the parent shows it to them alone and the APIs refuse
 * the others. Changes are made on Boarding > Hostel and Mess and Laundry; nothing is written here.
 */
export function BoardingPanel({ studentId }: { studentId: string }) {
  const [stay, setStay] = useState<string | null | undefined>(undefined);
  const [mess, setMess] = useState<string | null | undefined>(undefined);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    setFailed(false);
    apiFetch<{ data: StudentHostel }>(`/api/v1/students/${studentId}/hostel`)
      .then((body) => setStay(currentStay(body.data.history)))
      .catch(() => setFailed(true));
    apiFetch<{ data: { history: MessStay[] } }>(`/api/v1/students/${studentId}/mess`)
      .then((body) => setMess(currentMess(body.data.history)))
      .catch(() => setFailed(true));
  }, [studentId]);

  return (
    <section className="flex flex-col gap-1 text-sm">
      <h2 className="font-medium">Hostel and mess</h2>
      {failed && <p className="text-alert">Could not load the hostel and mess.</p>}
      <p>Hostel: {stay === undefined ? "…" : (stay ?? "Day scholar (no bed)")}</p>
      <p>Mess: {mess === undefined ? "…" : (mess ?? "No mess plan")}</p>
      <p className="text-ink-muted">Change them on Boarding &gt; Hostel and Boarding &gt; Mess and Laundry.</p>
    </section>
  );
}
