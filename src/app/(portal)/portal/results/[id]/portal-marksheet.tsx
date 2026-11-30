"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { useParams, useSearchParams } from "next/navigation";
import { Button } from "@/components/ui/button";
import { MARKSHEET_ORDER, MarksheetSheet } from "@/components/results/marksheet-sheet";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { componentColumns, type MarksheetBatch } from "@/modules/results/marksheet";

type Batch = MarksheetBatch & { estd: string | null };

/** The stored published result as the school prints it; the database checks the child. */
export function PortalMarksheet() {
  const { id } = useParams<{ id: string }>();
  const studentId = useSearchParams().get("studentId") ?? "";
  const [batch, setBatch] = useState<Batch | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    apiFetch<{ data: Batch }>(
      `/api/v1/portal/results/${id}?studentId=${encodeURIComponent(studentId)}`,
    )
      .then((body) => setBatch(body.data))
      .catch((cause) =>
        setError(cause instanceof ApiError ? cause.message : "Could not load this."),
      );
  }, [id, studentId]);

  if (!batch) return <p className="text-sm text-ink-muted">{error ?? "Loading…"}</p>;
  const columns = componentColumns(batch.students, MARKSHEET_ORDER);
  return (
    <div className="mx-auto w-full max-w-[210mm] bg-surface">
      <div className="mb-3 flex items-center justify-between gap-2 print:hidden">
        <Link href="/portal/home" className="text-sm text-primary underline">
          Back
        </Link>
        <Button size="sm" onClick={() => window.print()}>
          Print
        </Button>
      </div>
      <div className="overflow-x-auto">
        {batch.students.map((student) => (
          <MarksheetSheet
            key={student.student_id ?? student.full_name}
            batch={batch}
            student={student}
            columns={columns}
            signature={null}
            estd={batch.estd}
          />
        ))}
      </div>
    </div>
  );
}
