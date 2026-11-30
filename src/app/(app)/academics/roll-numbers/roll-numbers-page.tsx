"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable, type Column } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import type { RollPage, RollRow } from "@/modules/exams/numbers";
import { RowActions } from "../row-actions";

type ClassOption = { value: string; label: string; sections: { value: string; label: string }[] };
type YearRow = { id: string; label_bs: string };

/** Roll numbers: one class section and year at a time, paged; auto-assign or edit one. */
export function RollNumbersPage() {
  const toast = useToast();
  const [years, setYears] = useState<{ value: string; label: string }[]>([]);
  const [classes, setClasses] = useState<ClassOption[]>([]);
  const [pick, setPick] = useState({ yearId: "", classId: "", sectionId: "" });
  const [data, setData] = useState<RollPage | null>(null);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("ready");
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [version, setVersion] = useState(0);
  const [editing, setEditing] = useState<RollRow | null>(null);
  const [rollText, setRollText] = useState("");
  const [editError, setEditError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [confirmAuto, setConfirmAuto] = useState(false);

  useEffect(() => {
    apiFetch<{ data: { rows: YearRow[] } }>("/api/v1/academic-years")
      .then((body) => {
        const list = body.data.rows.map((row) => ({ value: row.id, label: row.label_bs }));
        setYears(list);
        setPick((current) => ({ ...current, yearId: current.yearId || list[0]?.value || "" }));
      })
      .catch(() => setYears([]));
    apiFetch<{ data: { rows: ClassOption[] } }>("/api/v1/classes/options")
      .then((body) => setClasses(body.data.rows))
      .catch(() => setClasses([]));
  }, []);

  const sections = classes.find((item) => item.value === pick.classId)?.sections ?? [];
  const needsSection = sections.length > 0;
  const ready = Boolean(pick.yearId && pick.classId && (!needsSection || pick.sectionId));

  useEffect(() => {
    if (!ready) {
      setData(null);
      return;
    }
    const controller = new AbortController();
    const query = new URLSearchParams({
      yearId: pick.yearId,
      classId: pick.classId,
      page: String(page),
      pageSize: String(pageSize),
    });
    if (pick.sectionId) query.set("sectionId", pick.sectionId);
    setStatus("loading");
    apiFetch<{ data: RollPage }>(`/api/v1/roll-numbers?${query.toString()}`, {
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
  }, [ready, pick, page, pageSize, version]);

  const choose = (patch: Partial<typeof pick>) => {
    setPage(1);
    setPick((current) => ({ ...current, ...patch }));
  };

  async function saveRoll() {
    if (!editing) return;
    setEditError(null);
    const text = rollText.trim();
    const rollNo = text === "" ? null : Number(text);
    if (rollNo !== null && !(Number.isInteger(rollNo) && rollNo >= 1 && rollNo <= 9999)) {
      setEditError("Roll: a whole number from 1 to 9999, or empty to clear.");
      return;
    }
    setSaving(true);
    try {
      await apiFetch("/api/v1/roll-numbers", {
        method: "PUT",
        json: { yearId: pick.yearId, studentId: editing.student_id, rollNo },
      });
      setEditing(null);
      setVersion((value) => value + 1);
      toast.show("Roll number saved.");
    } catch (cause) {
      setEditError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  const columns: Column<RollRow>[] = [
    {
      key: "roll",
      header: "Roll",
      numeric: true,
      cell: (row) => (row.roll_no === null ? "—" : String(row.roll_no)),
    },
    { key: "name", header: "Student", primary: true, cell: (row) => row.full_name },
    { key: "no", header: "Student no.", lowPriority: true, cell: (row) => row.student_no },
    {
      key: "actions",
      header: "",
      cell: (row) => (
        <RowActions
          label={`Actions for ${row.full_name}`}
          items={[
            {
              label: "Change roll",
              run: () => {
                setRollText(row.roll_no === null ? "" : String(row.roll_no));
                setEditError(null);
                setEditing(row);
              },
            },
          ]}
        />
      ),
    },
  ];

  const sectionLabel = sections.find((item) => item.value === pick.sectionId)?.label;
  const classLabel = classes.find((item) => item.value === pick.classId)?.label ?? "";

  return (
    <div className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-2">
        <h1 className="text-xl font-semibold">Roll Numbers</h1>
        <Button disabled={!ready || !data || data.total === 0} onClick={() => setConfirmAuto(true)}>
          Auto-assign by name
        </Button>
      </div>
      <p className="text-sm text-ink-muted">
        A roll number is unique in a class section for the academic year. Exams use these rolls for
        symbol numbers and admit cards.
      </p>
      <div className="flex flex-wrap items-end gap-3">
        <Select
          label="Academic year"
          className="w-full sm:w-40"
          options={years}
          value={pick.yearId}
          onChange={(event) => choose({ yearId: event.target.value })}
        />
        <Select
          label="Class"
          className="w-full sm:w-48"
          options={classes}
          placeholder="Choose"
          value={pick.classId}
          onChange={(event) => choose({ classId: event.target.value, sectionId: "" })}
        />
        {needsSection && (
          <Select
            label="Section"
            className="w-full sm:w-32"
            options={sections}
            placeholder="Choose"
            value={pick.sectionId}
            onChange={(event) => choose({ sectionId: event.target.value })}
          />
        )}
      </div>
      {!ready ? (
        <p className="text-sm text-ink-muted">Choose the year, class and section.</p>
      ) : (
        <>
          {data && data.without_roll > 0 && (
            <p className="text-sm text-alert">
              {data.without_roll} student{data.without_roll === 1 ? " has" : "s have"} no roll
              number.
            </p>
          )}
          <DataTable
            caption="Roll numbers"
            columns={columns}
            rows={data?.rows ?? []}
            rowKey={(row) => row.student_id}
            status={status}
            onRetry={() => setVersion((value) => value + 1)}
            emptyMessage="No active students in this section."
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
        </>
      )}

      <Modal
        open={editing !== null}
        onClose={() => setEditing(null)}
        dismissible={!saving}
        title={editing ? `Roll number: ${editing.full_name}` : ""}
        footer={
          <>
            <Button variant="secondary" onClick={() => setEditing(null)} disabled={saving}>
              Cancel
            </Button>
            <Button onClick={saveRoll} loading={saving}>
              Save
            </Button>
          </>
        }
      >
        <Input
          label="Roll number"
          inputMode="numeric"
          value={rollText}
          onChange={(event) => setRollText(event.target.value)}
          hint="Leave empty to clear."
          error={editError ?? undefined}
          data-autofocus
        />
      </Modal>

      <ConfirmDialog
        open={confirmAuto}
        title="Auto-assign roll numbers"
        summary={`Number all ${data?.total ?? 0} active students of ${classLabel}${
          sectionLabel ? ` section ${sectionLabel}` : ""
        } from 1 by name? Rolls typed by hand in this section are replaced. Running it again changes nothing.`}
        confirmLabel="Auto-assign"
        onCancel={() => setConfirmAuto(false)}
        onConfirm={async () => {
          try {
            const body = await apiFetch<{ data: { changed: number } }>(
              "/api/v1/roll-numbers/auto-assign",
              {
                json: {
                  yearId: pick.yearId,
                  classId: pick.classId,
                  sectionId: pick.sectionId || null,
                },
              },
            );
            setConfirmAuto(false);
            setVersion((value) => value + 1);
            toast.show(
              body.data.changed === 0
                ? "Already numbered. Nothing changed."
                : `${body.data.changed} roll number${body.data.changed === 1 ? "" : "s"} changed.`,
            );
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not assign.");
          }
        }}
      />
    </div>
  );
}
