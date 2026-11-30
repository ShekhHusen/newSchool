"use client";

import { useEffect, useState } from "react";
import { currentBsMonth } from "@/components/transport/transport-picker";
import { AsyncSelect, type AsyncOption } from "@/components/ui/async-select";
import { BsDatePicker } from "@/components/ui/bs-date-picker";
import { Button } from "@/components/ui/button";
import { ConfirmDialog } from "@/components/ui/confirm-dialog";
import { Select } from "@/components/ui/select";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { BS_MONTHS_EN, adToBs, bsToAd, formatBs, todayBs } from "@/lib/dates-bs";
import { formatRs } from "@/lib/format";
import type { AllocateResult, StayRow, StudentHostel } from "@/modules/hostel/schemas";
import { floorLabel } from "@/modules/hostel/schemas";
import { useHostelOptions } from "./hostel-options";

const month = (year: number, value: number) => `${BS_MONTHS_EN[value - 1]} ${year}`;
const bsDate = (ad: string) => formatBs(adToBs(ad), "D MMM YYYY");
const REASONS = { moved: "Moved", vacated: "Vacated", left: "Left school" } as const;

type Pending = { gender: boolean; message: string };

/**
 * Allocate a bed (Owner, Manager): pick the student (server search), the hostel and a vacant
 * bed (server search), the move-in date and the fee start month. A student who already has
 * a bed is moved. Boys / girls mismatch asks for a confirm; vacate asks for the date.
 */
export function AllocateTab() {
  const toast = useToast();
  const hostels = useHostelOptions();
  const now = currentBsMonth();
  const [student, setStudent] = useState<AsyncOption | null>(null);
  const [detail, setDetail] = useState<StudentHostel | null>(null);
  const [hostelId, setHostelId] = useState("");
  const [bed, setBed] = useState<AsyncOption | null>(null);
  const [startBs, setStartBs] = useState(todayBs());
  const [feeYear, setFeeYear] = useState(now.year);
  const [feeMonth, setFeeMonth] = useState(now.month);
  const [pending, setPending] = useState<Pending | null>(null);
  const [vacating, setVacating] = useState(false);
  const [vacateBs, setVacateBs] = useState(todayBs());
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const [version, setVersion] = useState(0);

  useEffect(() => {
    setDetail(null);
    if (!student) return;
    apiFetch<{ data: StudentHostel }>(`/api/v1/students/${student.value}/hostel`)
      .then((body) => setDetail(body.data))
      .catch(() => setError("Could not load the student's hostel."));
  }, [student, version]);

  const current: StayRow | undefined = detail?.history.find((row) => row.status === "active");

  async function allocate(confirmGender: boolean) {
    if (!student || !bed) return;
    setBusy(true);
    setError(null);
    try {
      const answer = await apiFetch<{ data: AllocateResult }>(
        `/api/v1/students/${student.value}/hostel`,
        {
          json: {
            bedId: bed.value,
            startDate: bsToAd(startBs),
            feeBsYear: feeYear,
            feeBsMonth: feeMonth,
            confirmGender,
          },
        },
      );
      setPending(null);
      setBed(null);
      setVersion((value) => value + 1);
      toast.show(resultMessage(answer.data));
    } catch (cause) {
      const code = cause instanceof ApiError ? cause.details.find((d) => d.path === "code")?.issue : null;
      if (code === "GENDER_MISMATCH" && cause instanceof ApiError) {
        setPending({ gender: true, message: cause.message });
      } else {
        setPending(null);
        setError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
      }
    } finally {
      setBusy(false);
    }
  }

  return (
    <section className="flex max-w-3xl flex-col gap-4">
      <div className="w-full sm:w-96">
        <AsyncSelect
          label="Student"
          endpoint="/api/v1/students/lookup"
          value={student}
          onChange={(option) => {
            setStudent(option);
            setError(null);
          }}
        />
      </div>
      {detail && (
        <div className="flex flex-col gap-1 text-sm">
          {current ? (
            <p>
              Now in {current.hostel_name} · Room {current.room_no} ({floorLabel(current.floor)}) ·
              Bed {current.bed_no} since {bsDate(current.start_date)}
              {current.fee_paisa != null && ` · ${formatRs(current.fee_paisa)} a month`}
            </p>
          ) : (
            <p className="text-ink-muted">
              No hostel bed ({detail.student.residence_type === "hostel" ? "marked hostel" : "day scholar"}).
            </p>
          )}
          {detail.history.filter((row) => row.status === "ended").length > 0 && (
            <ul className="text-ink-muted">
              {detail.history
                .filter((row) => row.status === "ended")
                .map((row) => (
                  <li key={row.id}>
                    {row.hostel_name} · Room {row.room_no} · Bed {row.bed_no} ·{" "}
                    {bsDate(row.start_date)} to {row.end_date ? bsDate(row.end_date) : ""} ·{" "}
                    {row.end_reason ? REASONS[row.end_reason] : ""}
                  </li>
                ))}
            </ul>
          )}
        </div>
      )}
      {student && (
        <div className="grid gap-3 sm:grid-cols-2">
          <Select
            label="Hostel"
            value={hostelId}
            placeholder="All hostels"
            options={hostels.map((item) => ({ value: item.id, label: item.name }))}
            onChange={(event) => {
              setHostelId(event.target.value);
              setBed(null);
            }}
          />
          <AsyncSelect
            key={hostelId}
            label={current ? "Move to bed (vacant)" : "Bed (vacant)"}
            endpoint={`/api/v1/hostel-occupancy?options=1${hostelId ? `&hostelId=${hostelId}` : ""}`}
            value={bed}
            onChange={setBed}
            placeholder="Type a room number"
          />
          <BsDatePicker
            label={current ? "Move date" : "Move-in date"}
            value={startBs}
            onChange={setStartBs}
            required
          />
          {!current && (
            <div className="grid grid-cols-2 gap-2">
              <Select
                label="Fee start month"
                value={String(feeMonth)}
                options={BS_MONTHS_EN.map((name, index) => ({ value: String(index + 1), label: name }))}
                onChange={(event) => setFeeMonth(Number(event.target.value))}
              />
              <Select
                label="Year (BS)"
                value={String(feeYear)}
                options={[now.year - 1, now.year, now.year + 1].map((year) => ({
                  value: String(year),
                  label: String(year),
                }))}
                onChange={(event) => setFeeYear(Number(event.target.value))}
              />
            </div>
          )}
          <p className="text-sm text-ink-muted sm:col-span-2">
            {current
              ? "On a move the fee plan keeps one Hostel Fee line; a different fee starts from the first month not yet billed."
              : `The hostel fee is added to the fee plan from ${month(feeYear, feeMonth)}; the next dues run bills it.`}
          </p>
          <div className="flex flex-wrap gap-2 sm:col-span-2">
            <Button
              size="sm"
              disabled={!bed || !startBs || busy}
              loading={busy}
              onClick={() => setPending({ gender: false, message: "" })}
            >
              {current ? "Move" : "Allocate"}
            </Button>
            {current && (
              <Button size="sm" variant="ghost" onClick={() => setVacating(true)}>
                Vacate
              </Button>
            )}
          </div>
        </div>
      )}
      {error && (
        <p role="alert" className="text-sm text-alert">
          {error}
        </p>
      )}
      <ConfirmDialog
        open={pending !== null}
        tone="primary"
        title={pending?.gender ? "Hostel type differs" : current ? "Move student" : "Allocate bed"}
        summary={
          pending?.gender
            ? `${pending.message} Allocate anyway?`
            : `${student?.label ?? ""} → ${bed?.label ?? ""} from ${startBs ? bsDate(bsToAd(startBs)) : ""}.`
        }
        confirmLabel={pending?.gender ? "Allocate anyway" : current ? "Move" : "Allocate"}
        onCancel={() => setPending(null)}
        onConfirm={() => allocate(Boolean(pending?.gender))}
      />
      <ConfirmDialog
        open={vacating}
        title="Vacate bed"
        summary={
          <div className="flex flex-col gap-2">
            <p>
              The last night in the hostel. The Hostel Fee line bills through that month (months
              already billed stay billed) and the student becomes a day scholar.
            </p>
            <BsDatePicker label="Vacate date" value={vacateBs} onChange={setVacateBs} required />
          </div>
        }
        confirmLabel="Vacate"
        onCancel={() => setVacating(false)}
        onConfirm={async () => {
          if (!student) return;
          try {
            await apiFetch(`/api/v1/students/${student.value}/hostel/vacate`, {
              json: { endDate: bsToAd(vacateBs) },
            });
          } catch (cause) {
            throw new Error(cause instanceof ApiError ? cause.message : "Could not save.");
          }
          setVacating(false);
          setVersion((value) => value + 1);
          toast.show("Bed vacated.");
        }}
      />
    </section>
  );
}

function resultMessage(result: AllocateResult): string {
  if (result.unchanged) return "The student is already on this bed.";
  const parts = [result.moved ? "Moved." : "Bed allocated; the hostel fee is in the fee plan."];
  if (result.fee_moved && result.fee_from_bs_year && result.fee_from_bs_month) {
    parts.push(
      `The new fee ${formatRs(result.fee_paisa ?? 0)} starts in ${month(result.fee_from_bs_year, result.fee_from_bs_month)}, the first month not yet billed.`,
    );
  }
  if (result.over_capacity) {
    parts.push(`The room now has ${result.room_students} students for ${result.capacity} places.`);
  }
  if (result.gender_warning) parts.push("Allocated with the hostel type warning confirmed.");
  return parts.join(" ");
}
