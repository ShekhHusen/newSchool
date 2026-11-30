"use client";

import { useCallback, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { useListParams } from "@/components/ui/use-list-params";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { showBs } from "@/app/(app)/people/students/student-labels";

type Row = {
  id: string;
  phone: string;
  note: string | null;
  created_at: string;
  by_name: string | null;
};
type List = { total: number; rows: Row[] };

/** Numbers that never get an SMS (skipped and counted in announcements and reminders). */
export function OptOutTab() {
  const toast = useToast();
  const { params, update } = useListParams();
  const [list, setList] = useState<List | null>(null);
  const [state, setState] = useState<"loading" | "error" | "ready">("loading");
  const [phone, setPhone] = useState("");
  const [note, setNote] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [confirm, setConfirm] = useState<{ kind: "add" } | { kind: "remove"; row: Row } | null>(
    null,
  );
  const query = new URLSearchParams({
    page: String(params.page),
    pageSize: String(params.pageSize),
  }).toString();

  const load = useCallback(() => {
    setState("loading");
    apiFetch<{ data: List }>(`/api/v1/sms/opt-outs?${query}`)
      .then((body) => {
        setList(body.data);
        setState("ready");
      })
      .catch(() => setState("error"));
  }, [query]);
  useEffect(load, [load]);

  async function act() {
    try {
      if (confirm?.kind === "add") {
        await apiFetch("/api/v1/sms/opt-outs", { method: "POST", json: { phone, note } });
        setPhone("");
        setNote("");
        toast.show("Number added to the do-not-SMS list.");
      } else if (confirm?.kind === "remove") {
        await apiFetch(`/api/v1/sms/opt-outs/${confirm.row.id}`, { method: "DELETE" });
        toast.show("Number removed. It gets SMS again.");
      }
      setError(null);
      load();
    } catch (cause) {
      setError(
        cause instanceof ApiError ? (cause.details[0]?.issue ?? cause.message) : "Could not save.",
      );
    } finally {
      setConfirm(null);
    }
  }

  return (
    <section className="flex flex-col gap-2">
      <div className="flex flex-wrap items-end gap-2">
        <Input
          label="Mobile number"
          placeholder="98XXXXXXXX"
          value={phone}
          maxLength={20}
          onChange={(event) => setPhone(event.target.value)}
          className="w-48"
        />
        <Input
          label="Note"
          value={note}
          maxLength={200}
          onChange={(event) => setNote(event.target.value)}
          className="w-64"
        />
        <Button onClick={() => setConfirm({ kind: "add" })} disabled={phone.trim().length < 10}>
          Add to list
        </Button>
      </div>
      {error && <p className="text-sm text-alert">{error}</p>}
      <DataTable
        caption="Do not SMS"
        rows={list?.rows ?? []}
        rowKey={(row) => row.id}
        status={state}
        onRetry={load}
        emptyMessage="No number is on the list."
        columns={[
          { key: "phone", header: "Number", primary: true, cell: (row) => row.phone },
          { key: "note", header: "Note", cell: (row) => row.note ?? "—" },
          {
            key: "when",
            header: "Added",
            cell: (row) => `${showBs(row.created_at.slice(0, 10))} by ${row.by_name ?? "—"}`,
          },
          {
            key: "act",
            header: "",
            cell: (row) => (
              <Button
                size="sm"
                variant="secondary"
                onClick={() => setConfirm({ kind: "remove", row })}
              >
                Remove
              </Button>
            ),
          },
        ]}
        footer={
          <Pager
            mode="offset"
            total={list?.total ?? 0}
            page={params.page}
            pageSize={params.pageSize}
            onPageChange={(page) => update({ page })}
            onPageSizeChange={(pageSize) => update({ pageSize })}
          />
        }
      />
      <ConfirmDialog
        open={confirm !== null}
        title={confirm?.kind === "remove" ? "Remove this number?" : "Add this number?"}
        summary={
          confirm?.kind === "remove"
            ? `${confirm.row.phone} will get SMS again.`
            : `${phone.trim()} will never get an SMS from the school.`
        }
        confirmLabel={confirm?.kind === "remove" ? "Remove" : "Add"}
        tone={confirm?.kind === "remove" ? "danger" : "primary"}
        onConfirm={act}
        onCancel={() => setConfirm(null)}
      />
    </section>
  );
}
