"use client";

import { ProvisionalNote } from "@/components/ui/provisional-note";
import { bsYearOf } from "@/lib/calendar-status";
import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { ACTION_LABEL, type PlanRow, type Preview } from "@/modules/year-end/schemas";
import { RowActions } from "../../academics/row-actions";

type Option = { value: string; label: string };

/** Readiness, promotion plan with overrides, and the Owner's close of the year. */
/** The BS year after a fiscal year label such as "2083/84 (open)". */
const nextBsYear = (label: string | undefined) => {
  const year = bsYearOf(label);
  return year === null ? null : year + 1;
};

export function YearEndPage({ isOwner }: { isOwner: boolean }) {
  const toast = useToast();
  const [years, setYears] = useState<Option[]>([]);
  const [classes, setClasses] = useState<Option[]>([]);
  const [yearId, setYearId] = useState("");
  const [data, setData] = useState<Preview | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [version, setVersion] = useState(0);
  const [override, setOverride] = useState<PlanRow | null>(null);
  const [draft, setDraft] = useState({ action: "", toClassId: "", reason: "" });
  const [closing, setClosing] = useState(false);
  const [close, setClose] = useState({ confirm: "", reason: "" });
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    apiFetch<{ data: { rows: { id: string; label_bs: string; status: string }[] } }>(
      "/api/v1/fiscal-years",
    )
      .then((body) => {
        const list = body.data.rows.map((row) => ({
          value: row.id,
          label: `${row.label_bs} (${row.status})`,
        }));
        setYears(list);
        setYearId((current) => current || list[0]?.value || "");
      })
      .catch(() => setYears([]));
    apiFetch<{ data: { rows: Option[] } }>("/api/v1/classes/options")
      .then((body) => setClasses(body.data.rows.map(({ value, label }) => ({ value, label }))))
      .catch(() => setClasses([]));
  }, []);

  useEffect(() => {
    if (!yearId) return;
    const controller = new AbortController();
    setStatus("loading");
    apiFetch<{ data: Preview }>(
      `/api/v1/year-end?fiscalYearId=${yearId}&page=${page}&pageSize=${pageSize}`,
      {
        signal: controller.signal,
      },
    )
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [yearId, page, pageSize, version]);

  const closed = data?.status === "closed";

  async function run(action: () => Promise<unknown>, done: string) {
    setBusy(true);
    setError(null);
    try {
      await action();
      toast.show(done);
      setOverride(null);
      setClosing(false);
      setVersion((value) => value + 1);
    } catch (cause) {
      setError(
        cause instanceof ApiError
          ? (cause.details[0]?.issue ?? cause.message)
          : "Could not complete this.",
      );
    } finally {
      setBusy(false);
    }
  }

  const columns: Column<PlanRow>[] = [
    {
      key: "student",
      header: "Student",
      primary: true,
      cell: (row) => `${row.full_name} (${row.student_no})`,
    },
    {
      key: "class",
      header: "Class",
      cell: (row) => `${row.class_name}${row.section_name ? ` ${row.section_name}` : ""}`,
    },
    { key: "result", header: "Yearly result", cell: (row) => row.result ?? "Not published" },
    {
      key: "action",
      header: "Plan",
      cell: (row) => (
        <span className="flex flex-wrap items-center gap-1">
          {ACTION_LABEL[row.action]}
          {row.to_class_name ? ` to ${row.to_class_name}` : ""}
          {row.override_action && <Badge tone="primary">Changed: {row.override_reason}</Badge>}
        </span>
      ),
    },
    ...(closed
      ? []
      : [
          {
            key: "actions",
            header: "",
            cell: (row: PlanRow) => (
              <RowActions
                label={`Actions for ${row.full_name}`}
                items={[
                  {
                    label: "Change plan",
                    run: () => {
                      setError(null);
                      setDraft({
                        action: row.action,
                        toClassId: row.to_class_id ?? "",
                        reason: row.override_reason ?? "",
                      });
                      setOverride(row);
                    },
                  },
                  ...(row.override_action
                    ? [
                        {
                          label: "Back to the result's plan",
                          run: () =>
                            run(
                              () =>
                                apiFetch("/api/v1/year-end/override", {
                                  json: {
                                    academicYearId: data?.academic_year_id,
                                    studentId: row.student_id,
                                    action: null,
                                  },
                                }),
                              "Change removed.",
                            ),
                        },
                      ]
                    : []),
                ]}
              />
            ),
          },
        ]),
  ];

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Year-End</h1>
        {isOwner && data && !closed && (
          <Button
            variant="danger"
            disabled={!data.readiness.ready}
            disabledReason="Fix every check first."
            onClick={() => {
              setError(null);
              setClose({ confirm: "", reason: "" });
              setClosing(true);
            }}
          >
            Close the year
          </Button>
        )}
      </div>
      <Select
        label="Fiscal year"
        className="w-full sm:w-56"
        options={years}
        value={yearId}
        onChange={(event) => {
          setPage(1);
          setYearId(event.target.value);
        }}
      />
      {data && (
        <>
          {closed && data.run && (
            <p className="text-sm">
              Closed on {new Date(data.run.run_at).toLocaleString("en-IN")} · reason:{" "}
              {data.run.reason} ·{" "}
              {data.run.result
                ? `${data.run.result.promoted} promoted, ${data.run.result.held_back} stayed, ${data.run.result.passed_out} passed out`
                : ""}
            </p>
          )}
          <section className="rounded border border-line bg-surface p-4">
            <h2 className="mb-2 text-lg font-medium">Readiness</h2>
            <ul className="flex flex-col gap-1 text-sm">
              {data.readiness.checks.map((check) => (
                <li key={check.key} className="flex flex-wrap items-center gap-2">
                  <Badge tone={check.ok ? "primary" : "alert"}>
                    {check.ok ? "OK" : "Blocks the close"}
                  </Badge>
                  {check.label}
                  {check.key === "calendar" && (
                    // D-150: the year being opened may still be provisional.
                    <ProvisionalNote year={nextBsYear(years.find((row) => row.value === yearId)?.label)} />
                  )}
                  {!check.ok && (
                    <span className="text-ink-muted">
                      (
                      {check.key === "trial_balance"
                        ? `difference Rs. ${(check.count / 100).toFixed(2)}`
                        : `${check.count} left`}
                      {check.sample.length > 0 ? `: ${check.sample.join(", ")}` : ""})
                    </span>
                  )}
                </li>
              ))}
            </ul>
          </section>
          <p className="text-sm">
            Plan: {data.counts.promote} promote · {data.counts.stay} stay · {data.counts.passed_out}{" "}
            passed out
            {data.counts.overridden ? ` · ${data.counts.overridden} changed by hand` : ""}
          </p>
        </>
      )}
      <DataTable
        caption="Promotion plan"
        columns={columns}
        rows={data?.rows ?? []}
        rowKey={(row) => row.student_id}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No active students."
        footer={
          <Pager
            mode="offset"
            total={data?.total ?? 0}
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

      <Modal
        open={override !== null}
        onClose={() => setOverride(null)}
        dismissible={!busy}
        title={override ? `Plan for ${override.full_name}` : ""}
        footer={
          <>
            <Button variant="secondary" onClick={() => setOverride(null)} disabled={busy}>
              Cancel
            </Button>
            <Button
              loading={busy}
              onClick={() =>
                run(
                  () =>
                    apiFetch("/api/v1/year-end/override", {
                      json: {
                        academicYearId: data?.academic_year_id,
                        studentId: override?.student_id,
                        action: draft.action,
                        toClassId:
                          draft.action === "promote" && draft.toClassId ? draft.toClassId : null,
                        reason: draft.reason,
                      },
                    }),
                  "Plan changed.",
                )
              }
            >
              Save
            </Button>
          </>
        }
      >
        <div className="flex flex-col gap-3">
          <Select
            label="Action"
            options={Object.entries(ACTION_LABEL).map(([value, label]) => ({ value, label }))}
            value={draft.action}
            onChange={(event) => setDraft({ ...draft, action: event.target.value })}
          />
          {draft.action === "promote" && (
            <Select
              label="To class (empty = the next class)"
              options={classes}
              placeholder="Next class"
              value={draft.toClassId}
              onChange={(event) => setDraft({ ...draft, toClassId: event.target.value })}
            />
          )}
          <Input
            label="Reason"
            required
            maxLength={300}
            value={draft.reason}
            onChange={(event) => setDraft({ ...draft, reason: event.target.value })}
          />
          {error && <p className="text-sm text-alert">{error}</p>}
        </div>
      </Modal>

      <Modal
        open={closing}
        onClose={() => setClosing(false)}
        dismissible={!busy}
        title={`Close the year ${data?.label ?? ""}`}
        footer={
          <>
            <Button variant="secondary" onClick={() => setClosing(false)} disabled={busy}>
              Cancel
            </Button>
            <Button
              variant="danger"
              loading={busy}
              disabled={close.confirm.trim() !== data?.label || close.reason.trim().length < 3}
              onClick={() =>
                run(
                  () =>
                    apiFetch("/api/v1/year-end/close", {
                      json: { fiscalYearId: yearId, ...close },
                    }),
                  "The year is closed.",
                )
              }
            >
              Close the year
            </Button>
          </>
        }
      >
        <div className="flex flex-col gap-3 text-sm">
          <p className="text-alert">
            This promotes {data?.counts.promote ?? 0}, keeps {data?.counts.stay ?? 0} in their class
            and passes out {data?.counts.passed_out ?? 0} student(s), then closes the fiscal and
            academic year. A snapshot is kept; nothing is deleted. It cannot be undone here.
          </p>
          <Input
            label={`Type ${data?.label ?? "the year"} to confirm`}
            value={close.confirm}
            onChange={(event) => setClose({ ...close, confirm: event.target.value })}
          />
          <Input
            label="Reason"
            required
            maxLength={300}
            value={close.reason}
            onChange={(event) => setClose({ ...close, reason: event.target.value })}
          />
          {error && <p className="text-alert">{error}</p>}
        </div>
      </Modal>
    </div>
  );
}
