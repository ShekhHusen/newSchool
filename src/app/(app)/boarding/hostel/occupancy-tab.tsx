"use client";

import { useEffect, useState } from "react";
import { Badge } from "@/components/ui/badge";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";
import { adToBs, formatBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import {
  capacityNote,
  floorLabel,
  genderMismatch,
  hostelTypeLabel,
  type Occupancy,
} from "@/modules/hostel/schemas";
import { useHostelOptions } from "./hostel-options";

/**
 * Occupancy: one row per bed with filters hostel, floor, vacant and a search; server-paged
 * with occupied / vacant counts of the whole filter; A4 print of the room list.
 */
export function OccupancyTab({ office }: { office: boolean }) {
  const hostels = useHostelOptions();
  const [hostelId, setHostelId] = useState("");
  const [floor, setFloor] = useState("");
  const [vacant, setVacant] = useState(false);
  const [q, setQ] = useState("");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [data, setData] = useState<Occupancy | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);

  const filters = new URLSearchParams();
  if (hostelId) filters.set("hostelId", hostelId);
  if (/^-?\d{1,2}$/.test(floor.trim())) filters.set("floor", floor.trim());
  if (vacant) filters.set("vacant", "1");
  if (q.trim()) filters.set("q", q.trim());
  const filterKey = filters.toString();

  useEffect(() => {
    const controller = new AbortController();
    setStatus("loading");
    const query = new URLSearchParams(filterKey);
    query.set("page", String(page));
    query.set("pageSize", String(pageSize));
    apiFetch<{ data: Occupancy }>(`/api/v1/hostel-occupancy?${query.toString()}`, {
      signal: controller.signal,
    })
      .then((body) => {
        setData(body.data);
        setStatus("ready");
      })
      .catch(() => {
        if (!controller.signal.aborted) setStatus("error");
      });
    return () => controller.abort();
  }, [filterKey, page, pageSize, version]);

  const change = (apply: () => void) => {
    apply();
    setPage(1);
  };

  return (
    <section className="flex flex-col gap-3">
      <div className="grid gap-3 sm:grid-cols-4">
        <Select
          label="Hostel"
          value={hostelId}
          placeholder="All hostels"
          options={hostels.map((item) => ({
            value: item.id,
            label: `${item.name} (${hostelTypeLabel(item.hostel_type)})`,
          }))}
          onChange={(event) => change(() => setHostelId(event.target.value))}
        />
        <Input
          label="Floor (0 = ground)"
          inputMode="numeric"
          value={floor}
          onChange={(event) => change(() => setFloor(event.target.value))}
        />
        <Input
          label="Search student or room"
          value={q}
          onChange={(event) => change(() => setQ(event.target.value))}
        />
        <label className="flex items-center gap-2 self-end pb-2 text-sm">
          <input
            type="checkbox"
            checked={vacant}
            onChange={(event) => change(() => setVacant(event.target.checked))}
          />
          Vacant beds only
        </label>
      </div>
      <div className="flex flex-wrap items-center justify-between gap-2 text-sm">
        <p>
          {data ? `${data.total} beds · ${data.occupied} occupied · ${data.vacant} vacant` : ""}
        </p>
        <a
          className="text-primary underline"
          href={`/boarding/hostel/print?${filterKey}`}
          target="_blank"
          rel="noreferrer"
        >
          Print room list (A4)
        </a>
      </div>
      <DataTable
        caption="Hostel beds"
        rows={data?.rows ?? []}
        rowKey={(row) => row.bed_id}
        status={status}
        onRetry={() => setVersion((value) => value + 1)}
        emptyMessage="No bed matches. Add rooms on Hostels, rooms and wardens."
        columns={[
          { key: "hostel", header: "Hostel", lowPriority: true, cell: (row) => row.hostel_name },
          {
            key: "room",
            header: "Room",
            cell: (row) => {
              const note = capacityNote(row.room_students, row.capacity);
              return (
                <span className="flex flex-wrap items-center gap-1">
                  {row.room_no} · {floorLabel(row.floor)}
                  {note.warn && <Badge tone="alert">{note.text}</Badge>}
                </span>
              );
            },
          },
          { key: "bed", header: "Bed", cell: (row) => row.bed_no },
          {
            key: "student",
            header: "Student",
            primary: true,
            cell: (row) =>
              row.student_id ? (
                <span className="flex flex-wrap items-center gap-1">
                  {row.student_name} ({row.student_no})
                  {genderMismatch(row.hostel_type, row.gender) && (
                    <Badge tone="alert">Gender differs</Badge>
                  )}
                </span>
              ) : (
                <Badge>Vacant</Badge>
              ),
          },
          {
            key: "class",
            header: "Class",
            lowPriority: true,
            cell: (row) =>
              row.class_name
                ? row.section_name
                  ? `${row.class_name} ${row.section_name}`
                  : row.class_name
                : "",
          },
          {
            key: "since",
            header: "Since",
            lowPriority: true,
            cell: (row) => (row.start_date ? formatBs(adToBs(row.start_date), "D MMM YYYY") : ""),
          },
          ...(office
            ? [
                {
                  key: "fee",
                  header: "Monthly fee",
                  numeric: true,
                  cell: (row: Occupancy["rows"][number]) =>
                    row.fee_paisa == null ? "" : formatRs(row.fee_paisa),
                },
              ]
            : []),
        ]}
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
    </section>
  );
}
