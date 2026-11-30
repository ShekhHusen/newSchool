"use client";

import { Badge } from "@/components/ui/badge";
import { MasterTable } from "../master-table";

const APPLIES: Record<string, string> = {
  student: "Students",
  employee: "Employees",
  both: "Both",
};

/** Attendance types (FIELDS §28): pay factor for salary, leave flag, register code. */
export function AttendanceTypesPage({ canEdit }: { canEdit: boolean }) {
  return (
    <div className="flex flex-col gap-3">
      <h1 className="text-xl font-semibold">Attendance Types</h1>
      <MasterTable
        screen="attendance_types"
        endpoint="/api/v1/attendance-types"
        title="Attendance types"
        addLabel="Add type"
        canEdit={canEdit}
        emptyMessage="No attendance type yet."
        columns={[
          { key: "code", header: "Code", cell: (row) => String(row.code) },
          { key: "name", header: "Name", primary: true, cell: (row) => String(row.name) },
          {
            key: "applies",
            header: "Applies to",
            cell: (row) => APPLIES[String(row.applies_to)] ?? "—",
          },
          {
            key: "paid",
            header: "Paid fraction",
            cell: (row) => Number(row.paid_fraction).toFixed(2),
          },
          {
            key: "leave",
            header: "Leave",
            lowPriority: true,
            cell: (row) => (row.is_leave ? "Yes" : "No"),
          },
          {
            key: "short",
            header: "Register code",
            lowPriority: true,
            cell: (row) => String(row.short_code ?? row.code),
          },
          {
            key: "active",
            header: "Status",
            cell: (row) =>
              row.is_active ? <Badge tone="primary">Active</Badge> : <Badge>Off</Badge>,
          },
        ]}
      />
    </div>
  );
}
