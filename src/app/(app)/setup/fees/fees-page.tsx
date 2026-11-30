"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { Select } from "@/components/ui/select";
import { APPLIES_TO, BS_MONTHS, FEE_CATEGORIES, FEE_FREQUENCIES } from "@/config/form-fields";
import { useClassOptions } from "../../people/students/use-class-options";
import type { FieldValue } from "@/modules/form-config/field-config";
import { MasterTable, nameOf, rupees, yesNo } from "../master-table";
import { useAcademicYears, useFeeHeads } from "../use-options";

const label = (list: readonly { value: string; label: string }[], value: unknown) =>
  list.find((item) => item.value === String(value))?.label ?? "—";

/**
 * Classes and Fees (FIELDS §23, §24): fee heads, then the class default per head and BS
 * month for an academic year. Student plans and concessions are on Student Fee Plans.
 */
export function FeesPage({ canEdit }: { canEdit: boolean }) {
  const classes = useClassOptions();
  const { years, currentId } = useAcademicYears();
  const [headsVersion, setHeadsVersion] = useState(0);
  const heads = useFeeHeads(headsVersion);
  const [yearId, setYearId] = useState("");
  const [classId, setClassId] = useState("");
  const [headId, setHeadId] = useState("");

  useEffect(() => {
    if (!yearId && currentId) setYearId(currentId);
  }, [currentId, yearId]);

  return (
    <div className="flex flex-col gap-6">
      <h1 className="text-xl font-semibold">Classes and Fees</h1>
      <MasterTable
        screen="fee_heads"
        endpoint="/api/v1/fee-heads"
        title="Fee heads"
        addLabel="Add fee head"
        canEdit={canEdit}
        onChanged={() => setHeadsVersion((value) => value + 1)}
        emptyMessage="No fee head yet. Add Tuition, Computer, Exam…"
        columns={[
          { key: "name", header: "Fee head", primary: true, cell: (row) => String(row.name) },
          {
            key: "category",
            header: "Category",
            lowPriority: true,
            cell: (row) => label(FEE_CATEGORIES, row.category),
          },
          {
            key: "frequency",
            header: "Frequency",
            lowPriority: true,
            cell: (row) => label(FEE_FREQUENCIES, row.default_frequency),
          },
          {
            key: "refund",
            header: "Refundable",
            lowPriority: true,
            cell: (row) => yesNo(row.is_refundable),
          },
          {
            key: "code",
            header: "Ledger",
            lowPriority: true,
            cell: (row) => nameOf(row.accounts, "code"),
          },
          {
            key: "active",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Off</Badge>,
          },
        ]}
      />

      <section className="flex flex-col gap-3">
        <h2 className="text-base font-medium">Class fees (defaults)</h2>
        <div className="flex flex-wrap gap-3">
          <Select
            label="Academic year"
            className="w-36"
            value={yearId}
            onChange={(event) => setYearId(event.target.value)}
            options={years.map((year) => ({ value: year.id, label: year.label_bs }))}
          />
          <Select
            label="Class"
            className="w-40"
            placeholder="Choose…"
            value={classId}
            onChange={(event) => setClassId(event.target.value)}
            options={classes}
          />
        </div>
        {classId && yearId ? (
          <MasterTable
            screen="fee_structure_lines"
            endpoint="/api/v1/fee-structures"
            title={`Fees of ${classes.find((item) => item.value === classId)?.label ?? "class"}`}
            addLabel="Add class fee"
            canEdit={canEdit}
            canDelete
            filters={{ academicYearId: yearId, classId }}
            refs={(editing): Record<string, FieldValue> =>
              editing
                ? headId
                  ? { fee_head_id: headId }
                  : {}
                : { academic_year_id: yearId, class_id: classId, fee_head_id: headId }
            }
            formExtra={(editing) => (
              <Select
                label="Fee head"
                required={!editing}
                placeholder={editing ? `Keep: ${nameOf(editing.fee_heads)}` : "Choose…"}
                value={headId}
                onChange={(event) => setHeadId(event.target.value)}
                options={heads}
              />
            )}
            emptyMessage="No fee for this class yet."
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
                cell: (row) => (row.bs_month ? label(BS_MONTHS, row.bs_month) : "Every month"),
              },
              { key: "amount", header: "Amount", numeric: true, cell: (row) => rupees(row) },
              {
                key: "applies",
                header: "Students",
                lowPriority: true,
                cell: (row) => label(APPLIES_TO, row.applies_to),
              },
              {
                key: "due",
                header: "Due day",
                lowPriority: true,
                cell: (row) => String(row.due_day ?? "—"),
              },
            ]}
          />
        ) : (
          <p className="text-sm text-ink-muted">Choose a class to see and set its fees.</p>
        )}
      </section>
    </div>
  );
}
