"use client";

import { useEffect, useState } from "react";
import Link from "@/components/ui/app-link";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { adToBs, bsToAd } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import {
  STATUS_LABEL,
  isSeriesKey,
  takesFigure,
  type CutoverCheck,
  type Readiness,
} from "@/modules/cutover/schemas";
import { CalendarConfirm } from "./calendar-confirm";

const tone = (status: CutoverCheck["status"]) => (status === "ok" ? "primary" : status === "fail" ? "alert" : "neutral");
const shown = (check: CutoverCheck, value: number | null) =>
  value === null ? "—" : isSeriesKey(check.key) || !takesFigure(check.key) ? String(value) : formatRs(value);

/**
 * Cut-over: the cut-off and go-live dates, the old system's figures (totals, banks, last
 * numbers of every series) and every go-live check with OK / To do / Problem. Openings are
 * imported on Setup > Opening Balances. An A4 checklist is signed by the Accountant and Owner.
 */
export function CutoverPage({ isOwner = false }: { isOwner?: boolean }) {
  const toast = useToast();
  const [data, setData] = useState<Readiness | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [cutoffBs, setCutoffBs] = useState("");
  const [liveBs, setLiveBs] = useState("");
  const [values, setValues] = useState<Record<string, string>>({});
  const [savingKey, setSavingKey] = useState<string | null>(null);
  const [confirmDates, setConfirmDates] = useState(false);

  useEffect(() => {
    apiFetch<{ data: Readiness }>("/api/v1/cutover")
      .then((body) => {
        setData(body.data);
        if (body.data.cutoff_date) setCutoffBs(adToBs(body.data.cutoff_date));
        if (body.data.go_live_date) setLiveBs(adToBs(body.data.go_live_date));
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [version]);

  async function saveFigure(check: CutoverCheck) {
    setSavingKey(check.key);
    try {
      await apiFetch("/api/v1/cutover/controls", { json: { key: check.key, value: values[check.key] ?? "" } });
      setValues((all) => ({ ...all, [check.key]: "" }));
      setVersion((value) => value + 1);
      toast.show("Saved.");
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setSavingKey(null);
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Cut-over</h1>
        <div className="flex gap-3 text-sm">
          <Link className="text-primary underline" href="/setup/opening-balances">
            Opening balances
          </Link>
          <Link className="text-primary underline" href="/admin/number-series">
            Number series
          </Link>
          <a className="text-primary underline" href="/admin/cutover/print" target="_blank" rel="noreferrer">
            Print checklist (A4)
          </a>
        </div>
      </div>
      <p className="text-sm text-ink-muted">
        The year runs Baisakh 1 to Chaitra end: go live on Baisakh 1 with the opening balances as of
        the Chaitra end before. Rehearse on a copy first (docs/BACKUP.md).
      </p>
      <div className="grid max-w-xl gap-3 sm:grid-cols-3">
        <BsDatePicker label="Cut-off (openings as of)" value={cutoffBs} onChange={setCutoffBs} required />
        <BsDatePicker label="Go-live" value={liveBs} onChange={setLiveBs} required />
        <Button className="self-end" disabled={!cutoffBs || !liveBs} onClick={() => setConfirmDates(true)}>
          Save dates
        </Button>
      </div>
      {data?.configured && data.counts && (
        <p className="text-sm">
          {data.ok ? (
            <Badge tone="primary">Ready: no problem left</Badge>
          ) : (
            <Badge tone="alert">Not ready: {data.counts.fail} problem(s)</Badge>
          )}{" "}
          {data.counts.ok} OK · {data.counts.warn} to do · {data.counts.fail} problem(s)
        </p>
      )}
      {data?.configured && (
        <CalendarConfirm
          goLiveDate={data.go_live_date ?? null}
          isOwner={isOwner}
          onConfirmed={() => setVersion((value) => value + 1)}
        />
      )}
      <DataTable
        caption="Go-live checks"
        rows={data?.checks ?? []}
        rowKey={(check) => check.key}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No check."
        columns={[
          { key: "check", header: "Check", primary: true, cell: (check) => check.label },
          {
            key: "status",
            header: "Status",
            cell: (check) => <Badge tone={tone(check.status)}>{STATUS_LABEL[check.status]}</Badge>,
          },
          { key: "detail", header: "Detail", cell: (check) => check.detail },
          {
            key: "old",
            header: "Old system",
            numeric: true,
            cell: (check) => (takesFigure(check.key) ? shown(check, check.expected) : ""),
          },
          {
            key: "new",
            header: "SchoolFlow",
            numeric: true,
            cell: (check) => (takesFigure(check.key) ? shown(check, check.actual) : ""),
          },
          {
            key: "enter",
            header: "Enter old figure",
            cell: (check) =>
              takesFigure(check.key) && (
                <span className="flex items-end gap-1">
                  <Input
                    label={isSeriesKey(check.key) ? "Last number used" : "Rupees"}
                    inputMode="decimal"
                    value={values[check.key] ?? ""}
                    onChange={(event) => setValues((all) => ({ ...all, [check.key]: event.target.value }))}
                  />
                  <Button
                    size="sm"
                    variant="secondary"
                    loading={savingKey === check.key}
                    onClick={() => saveFigure(check)}
                  >
                    {values[check.key] ? "Save" : "Clear"}
                  </Button>
                </span>
              ),
          },
        ]}
      />
      <ConfirmDialog
        open={confirmDates}
        tone="primary"
        title="Save cut-over dates"
        summary={`Openings as of ${cutoffBs}, go-live ${liveBs}. Every check is run again against these dates.`}
        confirmLabel="Save dates"
        onCancel={() => setConfirmDates(false)}
        onConfirm={async () => {
          try {
            await apiFetch("/api/v1/cutover", {
              method: "PUT",
              json: { cutoffDate: bsToAd(cutoffBs), goLiveDate: bsToAd(liveBs) },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setConfirmDates(false);
          setVersion((value) => value + 1);
          toast.show("Dates saved.");
        }}
      />
    </div>
  );
}
