"use client";

import { useEffect, useState } from "react";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Select } from "@/components/ui/select";
import { BS_MONTHS, CONCESSION_TYPES } from "@/config/form-fields";
import { apiFetch } from "@/lib/api-fetch";
import type { FieldValue } from "@/modules/form-config/field-config";
import { currentBsMonth } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { showBs } from "../../people/students/student-labels";
import { MasterTable, nameOf, rupees } from "../master-table";
import { useFeeHeads } from "../use-options";

type PlanLine = {
  fee_head_id: string;
  fee_head_name: string;
  class_amount_paisa: number | null;
  plan_amount_paisa: number | null;
  amount_paisa: number;
  concession_paisa: number;
  net_paisa: number;
};

const money = (value: number | null) => (value === null ? "—" : formatRs(value));
const TYPE = Object.fromEntries(CONCESSION_TYPES.map((item) => [item.value, item.label]));

/**
 * Student Fee Plans (FIELDS §25, §26, FR-10, FR-11): the effective monthly plan of one
 * student (class default → own amount → concessions), the student's own lines and
 * concessions. Changes here affect only this student's next dues.
 */
export function FeePlansPage({ canEdit }: { canEdit: boolean }) {
  const heads = useFeeHeads();
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [month, setMonth] = useState(String(currentBsMonth().month));
  const [lines, setLines] = useState<PlanLine[]>([]);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("ready");
  const [version, setVersion] = useState(0);
  const [headId, setHeadId] = useState("");

  useEffect(() => {
    if (!student) {
      setLines([]);
      return;
    }
    setStatus("loading");
    apiFetch<{ data: { lines: PlanLine[] } }>(
      `/api/v1/students/${student.value}/fee-plan?month=${month}`,
    )
      .then((body) => {
        setLines(body.data.lines);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [student, month, version]);

  const total = lines.reduce(
    (sum, line) => ({
      amount: sum.amount + line.amount_paisa,
      concession: sum.concession + line.concession_paisa,
      net: sum.net + line.net_paisa,
    }),
    { amount: 0, concession: 0, net: 0 },
  );
  const reload = () => setVersion((value) => value + 1);
  const headPicker = (required: boolean, keep?: string) => (
    <Select
      label="Fee head"
      required={required}
      placeholder={keep ? `Keep: ${keep}` : required ? "Choose…" : "Every head"}
      value={headId}
      onChange={(event) => setHeadId(event.target.value)}
      options={heads}
    />
  );

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Student Fee Plans</h1>
      <div className="flex flex-wrap items-end gap-3">
        <div className="w-full sm:w-96">
          <AsyncSelect
            label="Student"
            endpoint="/api/v1/students/lookup"
            value={student}
            onChange={setStudent}
            placeholder="Student number or name"
          />
        </div>
        <Select
          label="BS month"
          className="w-36"
          value={month}
          onChange={(event) => setMonth(event.target.value)}
          options={BS_MONTHS}
        />
      </div>

      {!student ? (
        <p className="text-sm text-ink-muted">Choose a student to see the fee plan.</p>
      ) : (
        <>
          <DataTable
            caption="Effective plan"
            status={status}
            rows={lines}
            rowKey={(row) => row.fee_head_id}
            emptyMessage="No fee for this month (no class fee and no own line)."
            columns={[
              { key: "head", header: "Fee head", primary: true, cell: (row) => row.fee_head_name },
              {
                key: "class",
                header: "Class default",
                numeric: true,
                cell: (row) => money(row.class_amount_paisa),
              },
              {
                key: "own",
                header: "Own amount",
                numeric: true,
                cell: (row) => money(row.plan_amount_paisa),
              },
              {
                key: "concession",
                header: "Concession",
                numeric: true,
                cell: (row) => money(row.concession_paisa),
              },
              {
                key: "net",
                header: "Due",
                numeric: true,
                cell: (row) => <span className="font-semibold">{money(row.net_paisa)}</span>,
              },
            ]}
            footer={
              <p className="px-3 py-2 text-right text-sm">
                Total {formatRs(total.amount)} · concession {formatRs(total.concession)} ·{" "}
                <span className="font-semibold">due {formatRs(total.net)}</span>
              </p>
            }
          />

          <MasterTable
            screen="student_fee_plan_lines"
            endpoint="/api/v1/fee-plan-lines"
            title="Own fee lines (replace the class default)"
            addLabel="Add own line"
            canEdit={canEdit}
            canDelete
            filters={{ studentId: student.value }}
            onChanged={reload}
            refs={(editing): Record<string, FieldValue> =>
              editing
                ? headId
                  ? { fee_head_id: headId }
                  : {}
                : { student_id: student.value, fee_head_id: headId }
            }
            formExtra={(editing) =>
              headPicker(!editing, editing ? nameOf(editing.fee_heads) : undefined)
            }
            emptyMessage="No own line: the class default applies."
            columns={[
              {
                key: "head",
                header: "Fee head",
                primary: true,
                cell: (row) => nameOf(row.fee_heads),
              },
              {
                key: "month",
                header: "Month",
                cell: (row) =>
                  row.bs_month
                    ? (BS_MONTHS[Number(row.bs_month) - 1]?.label ?? "—")
                    : "Every month",
              },
              { key: "amount", header: "Amount", numeric: true, cell: (row) => rupees(row) },
              {
                key: "reason",
                header: "Reason",
                lowPriority: true,
                cell: (row) => String(row.reason),
              },
            ]}
          />

          <MasterTable
            screen="concessions"
            endpoint="/api/v1/concessions"
            title="Concessions"
            addLabel="Add concession"
            canEdit={canEdit}
            canDelete
            filters={{ studentId: student.value }}
            onChanged={reload}
            refs={(editing): Record<string, FieldValue> =>
              editing
                ? headId
                  ? { fee_head_id: headId }
                  : {}
                : { student_id: student.value, fee_head_id: headId || null }
            }
            formExtra={(editing) =>
              headPicker(false, editing ? nameOf(editing.fee_heads) : undefined)
            }
            emptyMessage="No concession."
            columns={[
              {
                key: "type",
                header: "Type",
                primary: true,
                cell: (row) => TYPE[String(row.concession_type)] ?? "—",
              },
              {
                key: "head",
                header: "Fee head",
                cell: (row) => (row.fee_heads ? nameOf(row.fee_heads) : "Every head"),
              },
              {
                key: "value",
                header: "Value",
                numeric: true,
                cell: (row) =>
                  row.value_kind === "percent" ? `${String(row.percent)} %` : rupees(row),
              },
              {
                key: "valid",
                header: "Valid",
                lowPriority: true,
                cell: (row) =>
                  `${showBs(String(row.valid_from))} – ${row.valid_to ? showBs(String(row.valid_to)) : "open"}`,
              },
              {
                key: "active",
                header: "Status",
                cell: (row) =>
                  row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Off</Badge>,
              },
            ]}
          />
        </>
      )}
    </div>
  );
}
