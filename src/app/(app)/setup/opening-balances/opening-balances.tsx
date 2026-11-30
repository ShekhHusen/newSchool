"use client";

import { useEffect, useState } from "react";
import { ReverseDialog } from "@/components/money/reverse-dialog";
import { SimpleEntryForm } from "@/components/money/simple-entry-form";
import { adOf, paisaOf, useMoneyOptions } from "@/components/money/money-fields";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { Badge } from "@/components/ui/badge";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { DataTable } from "@/components/ui/data-table";
import { Input } from "@/components/ui/input";
import { Pager } from "@/components/ui/pager";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch, newIdempotencyKey } from "@/lib/api-fetch";
import { todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import { DEFAULT_PAGE_SIZE } from "@/lib/paging";
import { showBs } from "../../people/students/student-labels";
import { OpeningsImport } from "./openings-import";

type Row = {
  id: string;
  party_type: string;
  party_name: string;
  as_of: string;
  amount_paisa: number;
  old_ledger_name: string | null;
  status: string;
  entry_no: number;
  journal_entry_id: string;
};
const TYPES = [
  { value: "student", label: "Student" },
  { value: "cash", label: "Cash in hand" },
  { value: "bank", label: "Bank account" },
  { value: "supplier", label: "Supplier" },
];

const LOOKUPS: Record<string, { label: string; endpoint: string }> = {
  student: { label: "Student", endpoint: "/api/v1/students/lookup?all=1" },
  supplier: { label: "Supplier", endpoint: "/api/v1/suppliers/lookup?all=1" },
};

/** Direction choices: positive amount first (owes the school / money held / school owes supplier). */
function directions(partyType: string) {
  if (partyType === "student")
    return [
      { value: "owes", label: "Student owes the school" },
      { value: "advance", label: "Advance (school owes)" },
    ];
  if (partyType === "supplier")
    return [
      { value: "owes", label: "School owes the supplier" },
      { value: "advance", label: "Advance paid to the supplier" },
    ];
  return [
    { value: "owes", label: "Money held" },
    { value: "advance", label: "Overdrawn" },
  ];
}

/**
 * Opening balances against Opening Balance Equity (ARCHITECTURE §10): student (old
 * ledger name, date, amount; also from the admission form), cash and each bank. The
 * trial balance stays balanced. Suppliers (T1.17: positive = the school owes); employee
 * openings go through the API; stock openings are entered per item size on Inventory > Stock (T1.18).
 */
export function OpeningBalances({ canPost }: { canPost: boolean }) {
  const toast = useToast();
  const { banks } = useMoneyOptions();
  const [partyType, setPartyType] = useState("student");
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [bankId, setBankId] = useState("");
  const [asOf, setAsOf] = useState(todayBs());
  const [direction, setDirection] = useState("owes");
  const [amount, setAmount] = useState("");
  const [oldName, setOldName] = useState("");
  const [oldNo, setOldNo] = useState("");
  const [rows, setRows] = useState<Row[]>([]);
  const [total, setTotal] = useState(0);
  const [waiting, setWaiting] = useState(0);
  const [page, setPage] = useState(1);
  const [pageSize, setPageSize] = useState(DEFAULT_PAGE_SIZE);
  const [status, setStatus] = useState<"loading" | "error" | "ready">("loading");
  const [version, setVersion] = useState(0);
  const [reversing, setReversing] = useState<Row | null>(null);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    setStatus("loading");
    apiFetch<{ data: { rows: Row[]; total: number; unposted_students: number } }>(
      `/api/v1/opening-balances?page=${page}&pageSize=${pageSize}`,
    )
      .then((body) => {
        setRows(body.data.rows);
        setTotal(body.data.total);
        setWaiting(body.data.unposted_students);
        setStatus("ready");
      })
      .catch(() => setStatus("error"));
  }, [page, pageSize, version]);

  const paisa = paisaOf(amount);
  const partyId =
    partyType in LOOKUPS ? (student?.value ?? "") : partyType === "bank" ? bankId : "cash";
  const valid = (paisa ?? 0) > 0 && partyId !== "" && adOf(asOf) !== null;
  const signed = (paisa ?? 0) * (direction === "owes" ? 1 : -1);

  async function postFromForms() {
    setBusy(true);
    try {
      const body = await apiFetch<{ data: { posted: number } }>(
        "/api/v1/opening-balances/students",
        {
          money: true,
          idempotencyKey: newIdempotencyKey(),
        },
      );
      toast.show(`${body.data.posted} student openings posted.`);
      setVersion((value) => value + 1);
    } catch (cause) {
      toast.show(cause instanceof ApiError ? cause.message : "Could not post. Try again.", "alert");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex flex-col gap-5">
      <h1 className="text-xl font-semibold">Opening Balances</h1>
      {canPost && waiting > 0 && (
        <div className="flex flex-wrap items-center gap-3 rounded border border-line p-3 text-sm">
          <span>
            {waiting} students have an opening balance on their admission form that is not posted
            yet.
          </span>
          <Button size="sm" loading={busy} onClick={() => void postFromForms()}>
            Post them now
          </Button>
        </div>
      )}
      {canPost && <OpeningsImport onImported={() => setVersion((value) => value + 1)} />}
      {canPost && (
        <SimpleEntryForm
          endpoint="/api/v1/opening-balances"
          valid={valid}
          submitLabel="Post opening balance"
          summary={`${TYPES.find((type) => type.value === partyType)?.label}: ${formatRs(signed)} as of ${asOf}, against Opening Balance Equity.`}
          body={() => ({
            partyType,
            partyId: partyType === "cash" ? null : partyId,
            asOf: adOf(asOf),
            amount_paisa: signed,
            oldLedgerName: oldName,
            oldLedgerNo: oldNo,
          })}
          onSaved={() => {
            setAmount("");
            setOldName("");
            setOldNo("");
            setStudent(null);
            setVersion((value) => value + 1);
          }}
        >
          <Select
            label="For"
            value={partyType}
            onChange={(event) => {
              setPartyType(event.target.value);
              setStudent(null);
            }}
            options={TYPES}
          />
          {LOOKUPS[partyType] && (
            <AsyncSelect
              key={partyType}
              label={LOOKUPS[partyType].label}
              endpoint={LOOKUPS[partyType].endpoint}
              value={student}
              onChange={setStudent}
            />
          )}
          {partyType === "bank" && (
            <Select
              label="Bank account"
              required
              placeholder="Choose…"
              value={bankId}
              onChange={(event) => setBankId(event.target.value)}
              options={banks}
            />
          )}
          <BsDatePicker label="As of" required value={asOf} onChange={setAsOf} />
          <Select
            label="Direction"
            value={direction}
            onChange={(event) => setDirection(event.target.value)}
            options={directions(partyType)}
          />
          <Input
            label="Amount (Rs.)"
            required
            inputMode="decimal"
            value={amount}
            onChange={(event) => setAmount(event.target.value)}
          />
          <Input
            label="Old ledger name"
            value={oldName}
            maxLength={200}
            onChange={(event) => setOldName(event.target.value)}
          />
          <Input
            label="Old ledger number"
            value={oldNo}
            maxLength={50}
            onChange={(event) => setOldNo(event.target.value)}
          />
        </SimpleEntryForm>
      )}
      <DataTable
        caption="Opening balances"
        rows={rows}
        rowKey={(row) => row.id}
        status={status}
        emptyMessage="No opening balance yet."
        columns={[
          { key: "party", header: "For", primary: true, cell: (row) => row.party_name },
          { key: "date", header: "As of", cell: (row) => showBs(row.as_of) },
          {
            key: "old",
            header: "Old ledger",
            lowPriority: true,
            cell: (row) => row.old_ledger_name ?? "—",
          },
          {
            key: "amount",
            header: "Amount",
            numeric: true,
            cell: (row) => formatRs(row.amount_paisa),
          },
          {
            key: "status",
            header: "",
            cell: (row) =>
              row.status === "reversed" ? (
                <Badge tone="alert">REVERSED</Badge>
              ) : canPost ? (
                <Button size="sm" variant="ghost" onClick={() => setReversing(row)}>
                  Reverse
                </Button>
              ) : null,
          },
        ]}
        footer={
          <Pager
            mode="offset"
            total={total}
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
      <ReverseDialog
        entryId={reversing?.journal_entry_id ?? null}
        title={`Reverse opening of ${reversing?.party_name ?? ""}`}
        summary="The opening entry is reversed; post a new one with the right amount."
        onClose={() => setReversing(null)}
        onDone={() => {
          setReversing(null);
          setVersion((value) => value + 1);
        }}
      />
    </div>
  );
}
