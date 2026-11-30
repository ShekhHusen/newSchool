"use client";

import { useState } from "react";
import { Download, Upload } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { parseCsv, toCsv } from "@/lib/csv";
import { autoMap, type ImportKind } from "@/modules/imports/targets";
import type { ImportError } from "@/modules/imports/validate";

type Target = { key: string; label: string; required: boolean };
type Report = { total: number; valid: number; skipped: number[]; errors: ImportError[] };

function downloadText(name: string, text: string) {
  const url = URL.createObjectURL(new Blob([text], { type: "text/csv;charset=utf-8" }));
  const link = document.createElement("a");
  link.href = url;
  link.download = name;
  link.click();
  URL.revokeObjectURL(url);
}

/**
 * CSV import (T1.9, PRD FR-7): choose a file, map its columns, check it (dry-run, saves
 * nothing), download the error report, then import. Existing numbers are skipped.
 */
export function ImportDialog({
  kind,
  open,
  onClose,
  onImported,
}: {
  kind: ImportKind;
  open: boolean;
  onClose: () => void;
  onImported: (message: string) => void;
}) {
  const [csv, setCsv] = useState("");
  const [fileName, setFileName] = useState("");
  const [headers, setHeaders] = useState<string[]>([]);
  const [targets, setTargets] = useState<Target[]>([]);
  const [mapping, setMapping] = useState<Record<string, number>>({});
  const [dateFormat, setDateFormat] = useState<"bs" | "ad">("bs");
  const [report, setReport] = useState<Report | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const title = kind === "students" ? "Import students" : "Import employees";

  function reset() {
    setCsv("");
    setFileName("");
    setHeaders([]);
    setMapping({});
    setReport(null);
    setError(null);
  }

  async function chooseFile(file: File | undefined) {
    reset();
    if (!file) return;
    if (file.size > 5 * 1024 * 1024) {
      setError("The file must be 5 MB or smaller.");
      return;
    }
    const text = await file.text();
    const lines = parseCsv(text);
    if (lines.length < 2) {
      setError("The file needs a header row and at least one data row.");
      return;
    }
    try {
      const body = await apiFetch<{ data: { targets: Target[] } }>(
        `/api/v1/imports/${kind}/template?format=json`,
      );
      const head = lines[0] ?? [];
      setTargets(body.data.targets);
      setHeaders(head);
      setMapping(autoMap(head, body.data.targets));
      setCsv(text);
      setFileName(file.name);
    } catch {
      setError("Could not load the import columns. Try again.");
    }
  }

  async function send(dryRun: boolean) {
    setBusy(true);
    setError(null);
    try {
      const body = await apiFetch<{ data: { report: Report; created?: number; skipped?: number } }>(
        `/api/v1/imports/${kind}`,
        { json: { csv, mapping, dateFormat, dryRun } },
      );
      setReport(body.data.report);
      if (!dryRun) {
        onImported(
          `Imported ${body.data.created ?? 0}; skipped ${body.data.skipped ?? 0} already in the system.`,
        );
        reset();
      }
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not check the file. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <Modal
      open={open}
      onClose={() => {
        reset();
        onClose();
      }}
      dismissible={!busy}
      size="lg"
      title={title}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={busy}>
            Close
          </Button>
          <Button
            variant="secondary"
            onClick={() => void send(true)}
            disabled={!csv || busy}
            loading={busy}
          >
            Check file (dry run)
          </Button>
          <Button
            onClick={() => void send(false)}
            disabled={!report || report.errors.length > 0 || report.valid === 0 || busy}
          >
            <Upload className="size-4" aria-hidden />
            Import {report ? report.valid : ""} rows
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-3">
        <div className="flex flex-wrap items-end gap-3">
          <label className="flex flex-col gap-1 text-sm font-medium">
            CSV file
            <input
              type="file"
              accept=".csv,text/csv"
              className="text-sm"
              onChange={(event) => void chooseFile(event.target.files?.[0])}
            />
          </label>
          <Select
            label="Dates in the file"
            className="w-40"
            value={dateFormat}
            onChange={(event) => {
              setDateFormat(event.target.value as "bs" | "ad");
              setReport(null);
            }}
            options={[
              { value: "bs", label: "BS (2082-01-01)" },
              { value: "ad", label: "AD (2025-04-14)" },
            ]}
          />
          <a className="text-sm text-primary underline" href={`/api/v1/imports/${kind}/template`}>
            <Download className="mr-1 inline size-4" aria-hidden />
            Download template
          </a>
        </div>

        {headers.length > 0 && (
          <div>
            <p className="mb-2 text-sm text-ink-muted">
              {fileName}: match each column of the system to a column of your file.
            </p>
            <div className="grid gap-2 sm:grid-cols-2">
              {targets.map((target) => (
                <Select
                  key={target.key}
                  label={target.label}
                  required={target.required}
                  value={mapping[target.key] === undefined ? "" : String(mapping[target.key])}
                  onChange={(event) => {
                    setReport(null);
                    setMapping((current) => {
                      const next = { ...current };
                      if (event.target.value === "") delete next[target.key];
                      else next[target.key] = Number(event.target.value);
                      return next;
                    });
                  }}
                  placeholder="— not in the file —"
                  options={headers.map((header, index) => ({
                    value: String(index),
                    label: header || `Column ${index + 1}`,
                  }))}
                />
              ))}
            </div>
          </div>
        )}

        {report && (
          <div className="flex flex-col gap-2 rounded border border-line p-3 text-sm">
            <p>
              Rows: {report.total} · ready to import: {report.valid} · already in the system
              (skipped): {report.skipped.length} · with errors:{" "}
              {new Set(report.errors.map((item) => item.row)).size}
            </p>
            {report.errors.length > 0 && (
              <>
                <Button
                  variant="secondary"
                  size="sm"
                  className="self-start"
                  onClick={() =>
                    downloadText(
                      `${kind}-import-errors.csv`,
                      toCsv([
                        ["Row", "Column", "Problem"],
                        ...report.errors.map((item) => [item.row, item.column, item.message]),
                      ]),
                    )
                  }
                >
                  <Download className="size-4" aria-hidden />
                  Download error report
                </Button>
                <ul className="max-h-48 overflow-auto">
                  {report.errors.slice(0, 100).map((item, index) => (
                    <li key={index} className="border-b border-line py-1 text-alert">
                      Row {item.row} · {item.column}: {item.message}
                    </li>
                  ))}
                </ul>
                <p className="text-ink-muted">Nothing is imported until every row is correct.</p>
              </>
            )}
          </div>
        )}
        {error && (
          <p role="alert" className="text-sm text-alert">
            {error}
          </p>
        )}
      </div>
    </Modal>
  );
}
