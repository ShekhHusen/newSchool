"use client";

import { useEffect, useMemo, useState } from "react";
import { useFormConfig } from "@/components/form-config/use-form-config";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { bsToAd, todayBs } from "@/lib/dates-bs";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { changedMarks, countMarks, type Mark } from "@/modules/attendance/marking";
import type { AttendanceType, SyncResult } from "@/modules/attendance/schemas";

type SheetRow = {
  employee_id: string;
  code: string;
  full_name: string;
  designation: string;
  type_id: string | null;
  remark: string | null;
  suggested_type_id: string | null;
};
type Sheet = {
  date: string;
  day_off: string | null;
  /** Title of a confirmed staff holiday on this day (T5.1): no marking. */
  holiday: string | null;
  can_edit: boolean;
  total: number;
  unmarked: number;
  rows: SheetRow[];
};
const WORKED_NOTE = "Worked on holiday";

type Row = Mark & { code: string; name: string; designation: string };

const stored = (sheet: Sheet): Row[] =>
  sheet.rows.map((row) => ({
    id: row.employee_id,
    typeId: row.type_id,
    remark: row.remark,
    code: row.code,
    name: row.full_name,
    designation: row.designation,
  }));

/**
 * Employee attendance (T2.4): one BS day, paged staff list with a type per row.
 * On a holiday or weekly off the unmarked rows are pre-filled with Holiday; "Mark all
 * unmarked" fills every page at once on the server.
 * Saves carry a batchId (safe retry, newer marks by others win); staff marking stays
 * online: the device queue covers the teacher's student marks only (D-101).
 */
export function EmployeeAttendancePage() {
  const toast = useToast();
  const { config } = useFormConfig("employee_attendance");
  const remarkOn = Boolean(config?.fields.some((field) => field.key === "remark" && field.enabled));
  const [types, setTypes] = useState<AttendanceType[]>([]);
  const [dayBs, setDayBs] = useState(todayBs());
  const [q, setQ] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [sheet, setSheet] = useState<Sheet | null>(null);
  const [rows, setRows] = useState<Row[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [busy, setBusy] = useState(false);
  const date = dayBs ? bsToAd(dayBs) : "";

  useEffect(() => {
    apiFetch<{ data: { rows: AttendanceType[] } }>(
      "/api/v1/attendance-types?for=employee&pageSize=100",
    )
      .then((body) => setTypes(body.data.rows.filter((type) => type.is_active)))
      .catch(() => toast.show("Could not load the attendance types.", "alert"));
  }, [toast]);

  useEffect(() => {
    if (!date) return;
    const controller = new AbortController();
    const query = new URLSearchParams({ date, page: String(page), pageSize: String(pageSize) });
    if (q.trim()) query.set("q", q.trim());
    setStatus("loading");
    apiFetch<{ data: Sheet }>(`/api/v1/attendance/employees?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setSheet(body.data);
        // Holiday auto-fill: unmarked rows start with the suggested type (saved on Save).
        setRows(
          stored(body.data).map((row, index) => ({
            ...row,
            typeId: row.typeId ?? body.data.rows[index]?.suggested_type_id ?? null,
            remark: row.typeId ? row.remark : (body.data.day_off ?? row.remark),
          })),
        );
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [date, q, page, pageSize, version]);

  const loaded = useMemo(() => (sheet ? stored(sheet) : []), [sheet]);
  const toSave = changedMarks(rows, loaded);
  const counts = countMarks(rows);
  // A confirmed staff holiday (T5.1, D-128): only Holiday, or Present for staff who worked
  // (a daily-wage worker is paid for it, D-099 Q7). The database refuses anything else.
  const holidayTitle = sheet?.holiday ?? null;
  const canEdit = Boolean(sheet?.can_edit);
  const presentType = types.find((type) => type.code === "P");
  const holidayType = types.find((type) => type.code === "H");
  const workedOnHoliday = (row: Row) =>
    Boolean(holidayTitle && presentType && row.typeId === presentType.id);
  const setRow = (id: string, patch: Partial<Row>) =>
    setRows((list) => list.map((row) => (row.id === id ? { ...row, ...patch } : row)));

  async function run(action: () => Promise<string>) {
    setBusy(true);
    try {
      toast.show(await action());
      setVersion((value) => value + 1);
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not save.", "alert");
    } finally {
      setBusy(false);
    }
  }

  const save = () =>
    run(async () => {
      // batchId: a retried save is deduped by the server; newer marks by others win (T2.2b).
      const batchId = newIdempotencyKey();
      const clientMarkedAt = new Date().toISOString();
      const body = await apiFetch<{ data: SyncResult }>("/api/v1/attendance/employees", {
        method: "PUT",
        idempotencyKey: batchId,
        json: {
          date,
          batchId,
          rows: toSave.map((row) => ({
            employeeId: row.id,
            typeId: row.typeId,
            remark: remarkOn ? row.remark : null,
            clientMarkedAt,
          })),
        },
      });
      const { applied, conflicts } = body.data;
      return conflicts.length > 0
        ? `Saved ${applied} employee(s). ${conflicts.length} not changed: ${conflicts[0]?.marked_by_name ?? "someone"} already changed them.`
        : `Saved ${applied} employee(s).`;
    });

  const fillAll = () =>
    run(async () => {
      const body = await apiFetch<{ data: { filled: number; day_off: string | null } }>(
        "/api/v1/attendance/employees/fill",
        { method: "POST", json: { date } },
      );
      return `Marked ${body.data.filled} employee(s) ${body.data.day_off ? "Holiday" : "Present"}.`;
    });

  const typeOptions = types.map((type) => ({ value: type.id, label: type.name }));
  const loadedType = (id: string) => loaded.find((row) => row.id === id)?.typeId ?? null;
  // On a holiday: Holiday and Present only, plus a mark made before the holiday was added.
  const optionsFor = (row: Row) =>
    holidayTitle
      ? types
          .filter(
            (type) => type.code === "H" || type.code === "P" || type.id === loadedType(row.id),
          )
          .map((type) => ({
            value: type.id,
            label:
              type.code === "P"
                ? "Present (worked on holiday)"
                : type.code === "H"
                  ? type.name
                  : `${type.name} (marked before the holiday)`,
          }))
      : typeOptions;
  const chooseType = (row: Row, typeId: string | null) => {
    if (!holidayTitle) return setRow(row.id, { typeId });
    const worked = typeId !== null && typeId === presentType?.id;
    const holiday = typeId !== null && typeId === holidayType?.id;
    setRow(row.id, {
      typeId,
      remark: worked ? WORKED_NOTE : holiday ? holidayTitle : row.remark,
    });
  };

  return (
    <div className="flex flex-col gap-3 pb-20">
      <h1 className="text-xl font-semibold">Employee Attendance</h1>
      <div className="grid grid-cols-1 gap-2 sm:grid-cols-3">
        <BsDatePicker label="Day" value={dayBs} onChange={setDayBs} max={todayBs()} required />
        <Input
          label="Search"
          placeholder="Code or name"
          value={q}
          onChange={(event) => {
            setQ(event.target.value);
            setPage(1);
          }}
        />
      </div>
      {holidayTitle && (
        <p className="rounded border border-alert p-2 text-sm" role="status">
          <span className="font-medium text-alert">Holiday: {holidayTitle}</span>. The school is
          closed: unmarked staff are filled with Holiday and nobody can be marked absent or on
          leave. Choose Present only for staff who worked today (note &quot;{WORKED_NOTE}&quot;); a
          daily-wage worker is paid for that day, a monthly salary does not count it twice.
        </p>
      )}
      {!holidayTitle && sheet?.day_off && (
        <p className="rounded border border-line bg-bg p-2 text-sm">
          Day off: <span className="font-medium">{sheet.day_off}</span>. Unmarked staff are filled
          with Holiday.
        </p>
      )}
      {sheet && (
        <div className="flex flex-wrap items-center gap-2">
          {canEdit && sheet.unmarked > 0 && (
            <Button loading={busy} onClick={fillAll}>
              Mark all unmarked ({sheet.unmarked}) {sheet.day_off ? "Holiday" : "Present"}
            </Button>
          )}
          <span className="text-sm text-ink-muted">
            This page:{" "}
            {types
              .filter((type) => counts.byType[type.id])
              .map((type) => `${type.name} ${counts.byType[type.id]}`)
              .concat(counts.unmarked ? [`Not marked ${counts.unmarked}`] : [])
              .join(" · ") || "—"}
          </span>
        </div>
      )}
      <DataTable
        caption="Employee attendance"
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No active employee on this day."
        rows={rows}
        rowKey={(row) => row.id}
        columns={[
          { key: "code", header: "Code", lowPriority: true, cell: (row) => row.code },
          { key: "name", header: "Name", primary: true, cell: (row) => row.name },
          {
            key: "designation",
            header: "Designation",
            lowPriority: true,
            cell: (row) => row.designation,
          },
          {
            key: "type",
            header: "Attendance",
            cell: (row) => (
              <span className="flex flex-col gap-0.5">
                <Select
                  label={`Attendance of ${row.name}`}
                  className="min-w-[9rem] [&>label]:sr-only"
                  value={row.typeId ?? ""}
                  disabled={!canEdit}
                  placeholder="Not marked"
                  options={optionsFor(row)}
                  onChange={(event) => chooseType(row, event.target.value || null)}
                />
                {workedOnHoliday(row) && (
                  <span className="text-xs text-ink-muted">{WORKED_NOTE}</span>
                )}
              </span>
            ),
          },
          ...(remarkOn
            ? [
                {
                  key: "remark",
                  header: "Remark",
                  lowPriority: true,
                  cell: (row: Row) => (
                    <Input
                      label={`Remark for ${row.name}`}
                      className="[&>label]:sr-only"
                      maxLength={200}
                      disabled={!canEdit}
                      value={row.remark ?? ""}
                      onChange={(event) => setRow(row.id, { remark: event.target.value || null })}
                    />
                  ),
                },
              ]
            : []),
        ]}
        footer={
          <Pager
            mode="offset"
            total={sheet?.total ?? 0}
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
      {canEdit && (
        <div className="fixed inset-x-0 bottom-0 z-10 flex items-center justify-between gap-2 border-t border-line bg-surface px-4 py-2">
          <span className="text-sm text-ink-muted">
            {toSave.length ? `${toSave.length} change(s) on this page` : "No changes"}
          </span>
          <Button loading={busy} disabled={toSave.length === 0} onClick={save}>
            Save
          </Button>
        </div>
      )}
    </div>
  );
}
