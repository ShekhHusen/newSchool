"use client";

import { useRef, useState } from "react";
import { Upload } from "lucide-react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";

/** A CSV file from the API (a download, not a page). */
const TEMPLATE_URL = "/api/v1/imports/openings/template";

type Report = {
  posted: number;
  skipped: number[];
  errors: { row: number; message: string }[];
  total: number;
  dryRun?: boolean;
};

/**
 * CSV import of opening balances (T1.11, FR-7): Check file = dry run (nothing saved);
 * Import posts every row in one transaction, or nothing when any row is refused.
 */
export function OpeningsImport({ onImported }: { onImported: () => void }) {
  const toast = useToast();
  const input = useRef<HTMLInputElement>(null);
  const [csv, setCsv] = useState<string | null>(null);
  const [fileName, setFileName] = useState("");
  const [dateFormat, setDateFormat] = useState("bs");
  const [report, setReport] = useState<Report | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [confirming, setConfirming] = useState(false);

  async function send(dryRun: boolean) {
    if (!csv) return;
    setBusy(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: { report: Report } }>("/api/v1/imports/openings", {
        json: { csv, dateFormat, dryRun },
      });
      setReport(body.data.report);
      if (!dryRun) {
        toast.show(`${body.data.report.posted} openings posted.`);
        setCsv(null);
        setFileName("");
        onImported();
      }
    } catch (cause) {
      // A refused real run imports nothing; "Check file" again shows the rows.
      setError(cause instanceof ApiError ? cause.message : "Could not read the file. Try again.");
    } finally {
      setBusy(false);
      setConfirming(false);
    }
  }

  return (
    <section className="flex flex-col gap-2 rounded border border-line p-3">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h2 className="text-base font-medium">Import from CSV</h2>
        <a className="text-sm text-primary underline" href={TEMPLATE_URL} download>
          Download template
        </a>
      </div>
      <p className="text-sm text-ink-muted">
        Columns: Type (student, supplier, employee, cash, bank, stock), Party, Size, As of, Amount
        (negative = advance), Quantity and Rate (stock), Old ledger name, Old ledger no.
      </p>
      <div className="flex flex-wrap items-end gap-3">
        <input
          ref={input}
          type="file"
          accept=".csv,text/csv"
          className="hidden"
          onChange={async (event) => {
            const file = event.target.files?.[0];
            event.target.value = "";
            if (!file) return;
            if (file.size > 5 * 1024 * 1024) return setError("The file must be 5 MB or smaller.");
            setCsv(await file.text());
            setFileName(file.name);
            setReport(null);
            setError(null);
          }}
        />
        <Button variant="secondary" size="sm" onClick={() => input.current?.click()}>
          <Upload className="size-4" aria-hidden />
          {fileName || "Choose file"}
        </Button>
        <div className="w-40">
          <Select
            label="Dates in the file"
            value={dateFormat}
            onChange={(event) => setDateFormat(event.target.value)}
            options={[
              { value: "bs", label: "BS (2083-01-01)" },
              { value: "ad", label: "AD (2026-04-14)" },
            ]}
          />
        </div>
        <Button
          size="sm"
          variant="secondary"
          disabled={!csv}
          loading={busy}
          onClick={() => void send(true)}
        >
          Check file
        </Button>
        <Button
          size="sm"
          disabled={!csv || !report || report.errors.length > 0 || busy}
          onClick={() => setConfirming(true)}
        >
          Import
        </Button>
      </div>
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      {report && (
        <div className="flex flex-col gap-1 text-sm">
          <p>
            {report.total} rows · {report.dryRun === false ? "posted" : "would post"}{" "}
            {report.posted} · already posted (skipped) {report.skipped.length} · errors{" "}
            {report.errors.length}
          </p>
          {report.errors.length > 0 && (
            <ul className="list-disc pl-5 text-alert">
              {report.errors.slice(0, 50).map((item) => (
                <li key={`${item.row}-${item.message}`}>
                  Row {item.row}: {item.message}
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
      <ConfirmDialog
        open={confirming}
        title="Import opening balances?"
        summary={`${report?.posted ?? 0} openings will be posted against Opening Balance Equity. Rows already posted are skipped.`}
        confirmLabel="Import"
        onCancel={() => setConfirming(false)}
        onConfirm={() => send(false)}
      />
    </section>
  );
}
