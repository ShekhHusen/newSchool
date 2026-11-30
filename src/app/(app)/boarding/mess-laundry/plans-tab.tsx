"use client";

import { useEffect, useState } from "react";
import { currentBsMonth } from "@/components/transport/transport-picker";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { BS_MONTHS_EN } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { MessStay, MessStudent } from "@/modules/mess/schemas";
import { MasterTable, type MasterRow } from "../../setup/master-table";

const month = (year: number | null, value: number | null) =>
  year && value ? `${BS_MONTHS_EN[value - 1]} ${year}` : "";
type Plan = { id: string; name: string; monthly_fee_paisa: number; is_active: boolean };

/**
 * Mess plans (name, monthly fee) with archive; give a student a plan from a BS month (the
 * Mess Fee line on the fee plan), change or stop it; the students on each plan (paged).
 */
export function PlansTab({ canEdit }: { canEdit: boolean }) {
  const toast = useToast();
  const [version, setVersion] = useState(0);
  const [archiving, setArchiving] = useState<{ row: MasterRow; reload: () => void } | null>(null);
  const [plans, setPlans] = useState<Plan[]>([]);
  useEffect(() => {
    apiFetch<{ data: { rows: Plan[] } }>("/api/v1/mess-plans?pageSize=100")
      .then((body) => setPlans(body.data.rows))
      .catch(() => setPlans([]));
  }, [version]);
  const changed = () => setVersion((value) => value + 1);

  return (
    <div className="flex flex-col gap-4">
      <MasterTable
        screen="mess_plans"
        endpoint="/api/v1/mess-plans"
        title="Mess plans"
        addLabel="Add plan"
        canEdit={canEdit}
        canDelete
        deleteSummary="No student ever had this plan, so it is removed."
        filters={{ archived: "1", v: String(version) }}
        emptyMessage="No mess plan yet. Add e.g. Full board or Lunch only with its monthly fee."
        onChanged={changed}
        rowActions={(row, reload) =>
          canEdit && (
            <Button size="sm" variant="ghost" onClick={() => setArchiving({ row, reload })}>
              {row.is_active ? "Archive" : "Restore"}
            </Button>
          )
        }
        columns={[
          { key: "name", header: "Plan", primary: true, cell: (row) => String(row.name) },
          {
            key: "fee",
            header: "Monthly fee",
            numeric: true,
            cell: (row) => formatRs(Number(row.monthly_fee_paisa ?? 0)),
          },
          {
            key: "students",
            header: "Students",
            numeric: true,
            cell: (row) => String(row.students_count ?? 0),
          },
          {
            key: "status",
            header: "Status",
            cell: (row) => (row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Archived</Badge>),
          },
        ]}
      />
      <p className="text-sm text-ink-muted">
        A changed plan fee is for students given the plan from now; students already on it keep
        their fee plan amount (change it on Student Fee Plans).
      </p>
      {canEdit && <AssignPanel plans={plans.filter((plan) => plan.is_active)} onChanged={changed} />}
      <MessStudents plans={plans} version={version} />
      <ConfirmDialog
        open={archiving !== null}
        title={`${archiving?.row.is_active ? "Archive" : "Restore"} plan`}
        summary={
          archiving?.row.is_active
            ? "It takes no new students. Students already on it stay until changed or stopped."
            : "Students can be given it again."
        }
        confirmLabel={archiving?.row.is_active ? "Archive" : "Restore"}
        onCancel={() => setArchiving(null)}
        onConfirm={async () => {
          if (!archiving) return;
          try {
            await apiFetch(`/api/v1/mess-plans/${archiving.row.id}/archive`, {
              json: { active: !archiving.row.is_active },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          archiving.reload();
          setArchiving(null);
          changed();
          toast.show("Saved.");
        }}
      />
    </div>
  );
}

function AssignPanel({ plans, onChanged }: { plans: Plan[]; onChanged: () => void }) {
  const toast = useToast();
  const now = currentBsMonth();
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [history, setHistory] = useState<MessStay[]>([]);
  const [planId, setPlanId] = useState("");
  const [year, setYear] = useState(now.year);
  const [monthNo, setMonthNo] = useState(now.month);
  const [confirm, setConfirm] = useState<"assign" | "stop" | null>(null);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    setHistory([]);
    if (!student) return;
    apiFetch<{ data: { history: MessStay[] } }>(`/api/v1/students/${student.value}/mess`)
      .then((body) => setHistory(body.data.history))
      .catch(() => setHistory([]));
  }, [student, version]);
  const current = history.find((row) => row.status === "active");
  const plan = plans.find((row) => row.id === planId);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Give a student a plan</h2>
      <div className="grid gap-3 sm:grid-cols-4">
        <div className="sm:col-span-2">
          <AsyncSelect label="Student" endpoint="/api/v1/students/lookup" value={student} onChange={setStudent} />
        </div>
        <Select
          label="Plan"
          value={planId}
          placeholder="Choose a plan"
          options={plans.map((row) => ({ value: row.id, label: `${row.name} · ${formatRs(row.monthly_fee_paisa)}` }))}
          onChange={(event) => setPlanId(event.target.value)}
        />
        <div className="grid grid-cols-2 gap-2">
          <Select
            label="From month"
            value={String(monthNo)}
            options={BS_MONTHS_EN.map((name, index) => ({ value: String(index + 1), label: name }))}
            onChange={(event) => setMonthNo(Number(event.target.value))}
          />
          <Select
            label="Year (BS)"
            value={String(year)}
            options={[now.year - 1, now.year, now.year + 1].map((item) => ({ value: String(item), label: String(item) }))}
            onChange={(event) => setYear(Number(event.target.value))}
          />
        </div>
      </div>
      {student && (
        <p className="text-sm">
          {current
            ? `Now on ${current.plan_name} from ${month(current.start_bs_year, current.start_bs_month)} · ${formatRs(current.fee_paisa)} a month.`
            : "No mess plan."}
        </p>
      )}
      {history.filter((row) => row.status === "ended").length > 0 && (
        <ul className="text-sm text-ink-muted">
          {history
            .filter((row) => row.status === "ended")
            .map((row) => (
              <li key={row.id}>
                {row.plan_name} · {month(row.start_bs_year, row.start_bs_month)} to{" "}
                {month(row.end_bs_year, row.end_bs_month)} · {row.end_reason ?? ""}
              </li>
            ))}
        </ul>
      )}
      <div className="flex flex-wrap gap-2">
        <Button size="sm" disabled={!student || !planId} onClick={() => setConfirm("assign")}>
          {current ? "Change plan" : "Give plan"}
        </Button>
        {current && (
          <Button size="sm" variant="ghost" onClick={() => setConfirm("stop")}>
            Stop after {month(year, monthNo)}
          </Button>
        )}
      </div>
      <ConfirmDialog
        open={confirm !== null}
        tone={confirm === "assign" ? "primary" : "danger"}
        title={confirm === "assign" ? (current ? "Change mess plan" : "Give mess plan") : "Stop mess plan"}
        summary={
          confirm === "assign"
            ? `${student?.label ?? ""}: ${plan?.name ?? ""} (${formatRs(plan?.monthly_fee_paisa ?? 0)} a month) from ${month(year, monthNo)}. The Mess Fee line of the fee plan follows; months already billed stay as they are.`
            : `${student?.label ?? ""}: the mess plan ends after ${month(year, monthNo)} (never before the last month already billed).`
        }
        confirmLabel={confirm === "assign" ? "Save" : "Stop plan"}
        onCancel={() => setConfirm(null)}
        onConfirm={async () => {
          if (!student) return;
          try {
            if (confirm === "assign") {
              const answer = await apiFetch<{
                data: { unchanged: boolean; start_moved?: boolean; start_bs_year?: number; start_bs_month?: number };
              }>(`/api/v1/students/${student.value}/mess`, {
                json: { planId, startBsYear: year, startBsMonth: monthNo },
              });
              toast.show(
                answer.data.unchanged
                  ? "The student is already on this plan."
                  : answer.data.start_moved
                    ? `Saved. The new plan starts in ${month(answer.data.start_bs_year ?? null, answer.data.start_bs_month ?? null)}, the first month not yet billed.`
                    : "Saved; the mess fee is in the fee plan.",
              );
            } else {
              await apiFetch(`/api/v1/students/${student.value}/mess/stop`, {
                json: { endBsYear: year, endBsMonth: monthNo },
              });
              toast.show("Mess plan stopped.");
            }
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setConfirm(null);
          setVersion((value) => value + 1);
          onChanged();
        }}
      />
    </section>
  );
}

function MessStudents({ plans, version }: { plans: Plan[]; version: number }) {
  const [planId, setPlanId] = useState("");
  const [q, setQ] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [data, setData] = useState<{ total: number; fee_total_paisa: number; rows: MessStudent[] } | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");

  useEffect(() => {
    const controller = new AbortController();
    const query = new URLSearchParams({ page: String(page), pageSize: String(pageSize) });
    if (planId) query.set("planId", planId);
    if (q.trim()) query.set("q", q.trim());
    setStatus("loading");
    apiFetch<{ data: { total: number; fee_total_paisa: number; rows: MessStudent[] } }>(
      `/api/v1/mess-students?${query.toString()}`,
      { signal: controller.signal },
    )
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [planId, q, page, pageSize, version]);

  return (
    <section className="flex flex-col gap-2">
      <h2 className="text-base font-medium">Students on a plan</h2>
      <div className="grid gap-3 sm:grid-cols-3">
        <Select
          label="Plan"
          value={planId}
          placeholder="All plans"
          options={plans.map((row) => ({ value: row.id, label: row.name }))}
          onChange={(event) => {
            setPlanId(event.target.value);
            setPage(1);
          }}
        />
        <Input
          label="Search student"
          value={q}
          onChange={(event) => {
            setQ(event.target.value);
            setPage(1);
          }}
        />
      </div>
      <DataTable
        caption="Students on a mess plan"
        rows={data?.rows ?? []}
        rowKey={(row) => row.student_id}
        status={status}
        emptyMessage="No student is on a mess plan."
        columns={[
          { key: "name", header: "Student", primary: true, cell: (row) => `${row.full_name} (${row.student_no})` },
          {
            key: "class",
            header: "Class",
            lowPriority: true,
            cell: (row) => (row.class_name ? `${row.class_name}${row.section_name ? ` ${row.section_name}` : ""}` : ""),
          },
          {
            key: "kind",
            header: "Stays",
            lowPriority: true,
            cell: (row) => (row.residence_type === "hostel" ? "Hostel" : "Day scholar"),
          },
          { key: "plan", header: "Plan", cell: (row) => row.plan_name },
          { key: "from", header: "From", lowPriority: true, cell: (row) => month(row.start_bs_year, row.start_bs_month) },
          {
            key: "fee",
            header: "Monthly fee",
            numeric: true,
            cell: (row) => formatRs(row.plan_amount_paisa ?? row.fee_paisa),
          },
        ]}
        footer={
          <div className="flex flex-col gap-1">
            <p className="px-3 pt-2 text-right text-sm">
              {data?.total ?? 0} students · monthly mess fees{" "}
              <span className="font-semibold">{formatRs(data?.fee_total_paisa ?? 0)}</span>
            </p>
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
          </div>
        }
      />
    </section>
  );
}
