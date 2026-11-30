"use client";

import { ProvisionalNote } from "@/components/ui/provisional-note";
import { bsYearOf } from "@/lib/calendar-status";
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { bsDate } from "@/modules/exams/schemas";
import {
  sectionsFor,
  type Counts,
  type HolidayDraft,
  type Section,
} from "@/modules/new-year/schemas";

type Option = { value: string; label: string };

/** Choose what to copy, see the counts, run, read the report; confirm holiday drafts. */
export function NewYearPage({ roles }: { roles: readonly string[] }) {
  const toast = useToast();
  const allowed = sectionsFor(roles);
  const [years, setYears] = useState<Option[]>([]);
  const [fromId, setFromId] = useState("");
  const [toId, setToId] = useState("");
  const [chosen, setChosen] = useState<Section[]>(allowed.map((item) => item.value));
  const [preview, setPreview] = useState<Counts | null>(null);
  const [report, setReport] = useState<Counts | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState(false);
  const [drafts, setDrafts] = useState<{ rows: HolidayDraft[]; total: number } | null>(null);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [version, setVersion] = useState(0);
  const canConfirmHolidays = roles.includes("owner") || roles.includes("manager");

  useEffect(() => {
    apiFetch<{ data: { rows: { id: string; label_bs: string; status: string }[] } }>(
      "/api/v1/academic-years",
    )
      .then((body) => {
        const list = body.data.rows.map((row) => ({
          value: row.id,
          label: `${row.label_bs} (${row.status})`,
        }));
        setYears(list);
        setToId((current) => current || list[0]?.value || "");
        setFromId((current) => current || list[1]?.value || "");
      })
      .catch(() => setYears([]));
  }, []);

  useEffect(() => {
    setPreview(null);
    setError(null);
    if (!fromId || !toId || chosen.length === 0) return;
    apiFetch<{ data: Counts }>(
      `/api/v1/new-year/preview?fromId=${fromId}&toId=${toId}&sections=${chosen.join(",")}`,
    )
      .then((body) => setPreview(body.data))
      .catch((cause) => setError(cause instanceof ApiError ? cause.message : "Could not preview."));
  }, [fromId, toId, chosen, version]);

  useEffect(() => {
    if (!toId || !canConfirmHolidays) return;
    apiFetch<{ data: { rows: HolidayDraft[]; total: number } }>(
      `/api/v1/new-year/holidays?toId=${toId}&page=${page}&pageSize=${pageSize}`,
    )
      .then((body) => setDrafts(body.data))
      .catch(() => setDrafts(null));
  }, [toId, page, pageSize, version, canConfirmHolidays]);

  const toggle = (value: Section) =>
    setChosen((list) =>
      list.includes(value) ? list.filter((item) => item !== value) : [...list, value],
    );
  const label = (value: string) => allowed.find((item) => item.value === value)?.label ?? value;

  const draftColumns: Column<HolidayDraft>[] = [
    { key: "title", header: "Holiday", primary: true, cell: (row) => row.title },
    {
      key: "dates",
      header: "Dates",
      cell: (row) => `${bsDate(row.start_date)} – ${bsDate(row.end_date)}`,
    },
    {
      key: "confirm",
      header: "",
      cell: (row) => (
        <Button
          size="sm"
          variant="secondary"
          onClick={async () => {
            try {
              await apiFetch(`/api/v1/new-year/holidays/${row.id}/confirm`, { json: {} });
              toast.show("Holiday confirmed.");
              setVersion((value) => value + 1);
            } catch (cause) {
              toast.show(cause instanceof ApiError ? cause.message : "Could not confirm.", "alert");
            }
          }}
        >
          Confirm
        </Button>
      ),
    },
  ];

  return (
    <div className="flex max-w-4xl flex-col gap-4">
      <h1 className="text-xl font-semibold">New-Year Setup</h1>
      <p className="text-sm text-ink-muted">
        Copies last year&apos;s setup into the new year. Nothing that the new year already has is
        changed, and running it again copies nothing twice. Class subjects and the weekly off carry
        over by themselves.
      </p>
      <div className="flex flex-wrap items-end gap-3">
        <Select
          label="From year"
          className="w-full sm:w-48"
          options={years}
          value={fromId}
          onChange={(event) => setFromId(event.target.value)}
        />
        <Select
          label="To year"
          className="w-full sm:w-48"
          options={years}
          value={toId}
          onChange={(event) => setToId(event.target.value)}
        />
      </div>
      <ProvisionalNote year={bsYearOf(years.find((row) => row.value === toId)?.label)} />
      <fieldset className="rounded border border-line bg-surface p-4">
        <legend className="px-1 font-medium">What to copy</legend>
        <ul className="flex flex-col gap-2">
          {allowed.map((item) => (
            <li key={item.value} className="flex items-center justify-between gap-2 text-sm">
              <label className="flex items-center gap-2">
                <input
                  type="checkbox"
                  className="size-4 accent-primary"
                  checked={chosen.includes(item.value)}
                  onChange={() => toggle(item.value)}
                />
                {item.label}
              </label>
              <span className="text-ink-muted">
                {preview && preview[item.value] !== undefined
                  ? `${preview[item.value]} to copy`
                  : ""}
              </span>
            </li>
          ))}
        </ul>
      </fieldset>
      {error && <p className="text-sm text-alert">{error}</p>}
      <div>
        <Button onClick={() => setConfirm(true)} disabled={!preview || chosen.length === 0}>
          Copy
        </Button>
      </div>
      {report && (
        <section className="rounded border border-line bg-surface p-4 text-sm">
          <h2 className="mb-1 font-medium">Report</h2>
          <ul>
            {Object.entries(report)
              .filter(([key]) => key !== "run_id")
              .map(([key, value]) => (
                <li key={key}>
                  {label(key)}: {String(value)} copied
                </li>
              ))}
          </ul>
        </section>
      )}
      {canConfirmHolidays && drafts && drafts.total > 0 && (
        <section className="flex flex-col gap-2">
          <h2 className="text-lg font-medium">Holiday drafts to confirm</h2>
          <DataTable
            caption="Holiday drafts"
            columns={draftColumns}
            rows={drafts.rows}
            rowKey={(row) => row.id}
            footer={
              <Pager
                mode="offset"
                total={drafts.total}
                page={page}
                pageSize={pageSize}
                onPageChange={setPage}
                onPageSizeChange={(size) => {
                  setPageSize(size);
                  setPage(1);
                }}
              />
            }
          />
        </section>
      )}
      <ConfirmDialog
        open={confirm}
        title="Copy into the new year"
        summary={`Copy ${chosen.map((value) => `${preview?.[value] ?? 0} ${label(value).toLowerCase()}`).join(", ")}?`}
        confirmLabel="Copy"
        onCancel={() => setConfirm(false)}
        onConfirm={async () => {
          try {
            const body = await apiFetch<{ data: Counts }>("/api/v1/new-year/copy", {
              json: { fromId, toId, sections: chosen },
            });
            setReport(body.data);
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not copy.");
          }
          setConfirm(false);
          setVersion((value) => value + 1);
          toast.show("Copied.");
        }}
      />
    </div>
  );
}
