"use client";

import { useEffect, useState, type FormEvent } from "react";
import { Plus, Trash2 } from "lucide-react";
import { AddressPicker, type AddressValue } from "@/components/form-config/address-picker";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { bodyFrom, formValuesFrom } from "@/components/form-config/form-values";
import { ImageField } from "@/components/form-config/image-field";
import { TransportPicker, type TransportValue } from "@/components/transport/transport-picker";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { Select } from "@/components/ui/select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import type { ConfiguredField, FieldValue, ScreenConfig } from "@/modules/form-config/field-config";
import type { StudentDetail } from "@/modules/students/schemas";
import { BoardingPanel } from "./boarding-panel";
import type { StudentTransport } from "@/modules/transport/schemas";
import { sectionsOf, type ClassOption } from "./use-class-options";

const GROUPS: { title: string; keys: readonly string[] }[] = [
  {
    title: "Student",
    keys: ["student_no", "joined_on", "class_id", "section_id", "roll_no", "iemis_code"],
  },
  {
    title: "Personal",
    keys: [
      "full_name",
      "gender",
      "date_of_birth",
      "birth_certificate_no",
      "blood_group",
      "address",
    ],
  },
  { title: "Accounts", keys: ["old_ledger_name", "opening_date", "opening_balance"] },
];
const GROUPED = new Set([...GROUPS.flatMap((group) => group.keys), "transport"]);
const transportKey = (value: TransportValue | null) =>
  value ? `${value.stopId}:${value.startBsYear}-${value.startBsMonth}` : "";

type SaveAnswer = {
  data: {
    transport?: {
      over_capacity?: boolean;
      route_students?: number;
      capacity?: number | null;
      start_moved?: boolean;
    };
    transportError?: string;
  };
};

/** Toast text after a save, with the transport outcome (seats warning, or what failed). */
function savedMessage(base: string, answer: SaveAnswer) {
  if (answer.data.transportError) return `${base} ${answer.data.transportError}`;
  const transport = answer.data.transport;
  if (transport?.start_moved) {
    return `${base} Transport saved; the new stop starts on the first month not yet billed.`;
  }
  if (transport?.over_capacity) {
    return `${base} Transport saved; the route now has ${transport.route_students} students for ${transport.capacity} seats.`;
  }
  return base;
}

type GuardianRow = { key: string; id?: string; values: Record<string, string> };
let rowCounter = 0;
const newRow = (values: Record<string, string> = {}): GuardianRow => ({
  key: `g${(rowCounter += 1)}`,
  values,
});

/**
 * Admission and edit form (FIELDS §15, §16, §19), built from the school's Configure
 * settings. The student number is locked after the first save. Guardians are sent as a
 * full list; the database keeps their ids, adds new rows and removes dropped ones.
 */
export function StudentForm({
  open,
  studentId,
  config,
  guardianConfig,
  classes,
  showBoarding = false,
  onClose,
  onSaved,
}: {
  open: boolean;
  studentId: string | null;
  config: ScreenConfig;
  guardianConfig: ScreenConfig;
  classes: readonly ClassOption[];
  /** D-149 (B5): read-only hostel and mess of an existing student (office roles only). */
  showBoarding?: boolean;
  onClose: () => void;
  onSaved: (message: string) => void;
}) {
  const [values, setValues] = useState<Record<string, string>>({});
  const [original, setOriginal] = useState<Record<string, string>>({});
  const [guardians, setGuardians] = useState<GuardianRow[]>([]);
  const [photoUrl, setPhotoUrl] = useState<string | null>(null);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [loading, setLoading] = useState(false);
  const [saving, setSaving] = useState(false);
  const [transport, setTransport] = useState<TransportValue | null>(null);
  const [transportOriginal, setTransportOriginal] = useState("");
  const visible = config.fields.filter((field) => field.enabled);
  const guardianFields = guardianConfig.fields.filter((field) => field.enabled);
  const transportOn = visible.some((field) => field.key === "transport");

  useEffect(() => {
    if (!open) return;
    setErrors({});
    setFormError(null);
    setPhotoUrl(null);
    setTransport(null);
    setTransportOriginal("");
    if (!studentId) {
      setValues({});
      setOriginal({});
      setGuardians([
        newRow({ relation: "father", is_primary: "true" }),
        newRow({ relation: "mother" }),
      ]);
      apiFetch<{ data: { studentNo: string } }>("/api/v1/students/next-number")
        .then((body) => setValues((current) => ({ student_no: body.data.studentNo, ...current })))
        .catch(() => undefined);
      return;
    }
    setLoading(true);
    apiFetch<{ data: StudentDetail }>(`/api/v1/students/${studentId}`)
      .then((body) => {
        const loaded = formValuesFrom(config.fields, body.data);
        setValues(loaded);
        setOriginal(loaded);
        setPhotoUrl(body.data.photoUrl ?? null);
        setGuardians(
          body.data.guardians.map((row) => ({
            ...newRow(formValuesFrom(guardianConfig.fields, row)),
            id: row.id,
          })),
        );
      })
      .catch(() => setFormError("Could not load this student. Close and try again."))
      .finally(() => setLoading(false));
    apiFetch<{ data: StudentTransport }>(`/api/v1/students/${studentId}/transport`)
      .then((body) => {
        const current = body.data.current;
        const loaded = current
          ? {
              stopId: current.stop_id,
              startBsYear: current.start_bs_year,
              startBsMonth: current.start_bs_month,
            }
          : null;
        setTransport(loaded);
        setTransportOriginal(transportKey(loaded));
      })
      .catch(() => undefined);
  }, [open, studentId, config.fields, guardianConfig.fields]);

  const set = (key: string, value: string) =>
    setValues((current) => ({ ...current, [key]: value }));

  async function submit(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setErrors({});
    setFormError(null);
    const body: Record<string, FieldValue | Record<string, FieldValue>[]> = bodyFrom(
      visible,
      values,
      studentId ? original : null,
    );
    if (studentId) delete body.student_no;
    delete body.roll_no;
    delete body.transport;
    const sendTransport = transportOn && transportKey(transport) !== transportOriginal;
    body.guardians = guardians.map((row) => ({
      ...(row.id ? { id: row.id } : {}),
      ...bodyFrom(guardianFields, row.values, null),
    }));
    const json = sendTransport ? { ...body, transport } : body;
    try {
      if (studentId) {
        const answer = await apiFetch<SaveAnswer>(`/api/v1/students/${studentId}`, {
          method: "PATCH",
          json,
        });
        onSaved(savedMessage("Student saved.", answer));
      } else {
        const answer = await apiFetch<SaveAnswer>("/api/v1/students", { json });
        onSaved(savedMessage("Student admitted.", answer));
      }
    } catch (cause) {
      if (cause instanceof ApiError && cause.details.length > 0) {
        setErrors(Object.fromEntries(cause.details.map((detail) => [detail.path, detail.issue])));
      }
      setFormError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  const renderField = (field: ConfiguredField) => {
    if (field.key === "student_no") {
      return (
        <Input
          key={field.key}
          label={field.label}
          required
          maxLength={field.maxLength}
          value={values.student_no ?? ""}
          disabled={studentId !== null}
          hint={studentId ? "Permanent; cannot be changed." : "Permanent after saving."}
          error={errors.student_no}
          onChange={(event) => set("student_no", event.target.value)}
        />
      );
    }
    if (field.key === "roll_no") {
      return (
        <Input
          key={field.key}
          label={field.label}
          value={values.roll_no ?? ""}
          readOnly
          disabled
          hint="Set in Academics > Roll Numbers."
        />
      );
    }
    if (field.key === "class_id") {
      return (
        <Select
          key={field.key}
          label="Class"
          required
          placeholder="Choose…"
          value={values.class_id ?? ""}
          error={errors.class_id}
          options={classes}
          onChange={(event) =>
            setValues((current) => ({ ...current, class_id: event.target.value, section_id: "" }))
          }
        />
      );
    }
    if (field.key === "section_id") {
      return (
        <Select
          key={field.key}
          label="Section"
          placeholder="—"
          value={values.section_id ?? ""}
          error={errors.section_id}
          options={sectionsOf(classes, values.class_id ?? "")}
          onChange={(event) => set("section_id", event.target.value)}
        />
      );
    }
    if (field.type === "image") {
      return (
        <ImageField
          key={field.key}
          label={field.label}
          uploadEndpoint="/api/v1/students/photo-upload"
          previewUrl={photoUrl}
          disabled={false}
          onUploaded={(path, localUrl) => {
            set(field.key, path);
            setPhotoUrl(localUrl);
          }}
          onCleared={() => {
            set(field.key, "");
            setPhotoUrl(null);
          }}
        />
      );
    }
    if (field.type === "address") {
      return (
        <AddressPicker
          key={field.key}
          label={field.label}
          required={field.required}
          value={addressOf(values)}
          errors={errors as Partial<Record<keyof AddressValue, string>>}
          onChange={(address) => setValues((current) => ({ ...current, ...address }))}
        />
      );
    }
    return (
      <ConfiguredInput
        key={field.key}
        field={field}
        value={values[field.key] ?? ""}
        error={errors[field.key]}
        onChange={(value) => set(field.key, value)}
      />
    );
  };

  const others = visible.filter((field) => !GROUPED.has(field.key));

  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      size="lg"
      title={studentId ? "Edit student" : "Admit student"}
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button type="submit" form="student-form" loading={saving} disabled={loading}>
            {studentId ? "Save" : "Admit student"}
          </Button>
        </>
      }
    >
      {loading ? (
        <p className="text-sm text-ink-muted">Loading…</p>
      ) : (
        <form id="student-form" onSubmit={submit} className="flex flex-col gap-4" noValidate>
          {GROUPS.map((group) => (
            <Section key={group.title} title={group.title}>
              {visible.filter((field) => group.keys.includes(field.key)).map(renderField)}
            </Section>
          ))}
          <Section title="Guardians">
            {guardians.map((row, index) => (
              <GuardianEditor
                key={row.key}
                index={index}
                fields={guardianFields}
                values={row.values}
                errors={errors}
                onChange={(next) =>
                  setGuardians((current) =>
                    current.map((item) =>
                      item.key === row.key ? { ...item, values: next } : item,
                    ),
                  )
                }
                onRemove={() =>
                  setGuardians((current) => current.filter((item) => item.key !== row.key))
                }
              />
            ))}
            {guardians.length < 6 && (
              <div className="sm:col-span-2">
                <Button
                  variant="secondary"
                  size="sm"
                  onClick={() =>
                    setGuardians((current) => [...current, newRow({ relation: "other" })])
                  }
                >
                  <Plus className="size-4" aria-hidden />
                  Add guardian
                </Button>
              </div>
            )}
          </Section>
          {showBoarding && studentId && <BoardingPanel studentId={studentId} />}
          {transportOn && (
            <Section title="Transport">
              <TransportPicker value={transport} onChange={setTransport} />
              {transportOriginal !== "" && transport === null && (
                <p className="text-sm sm:col-span-2">
                  Saving ends transport after this month; the fee stops from next month.
                </p>
              )}
            </Section>
          )}
          {others.length > 0 && <Section title="Other details">{others.map(renderField)}</Section>}
          {formError && (
            <p role="alert" className="text-sm text-alert">
              {formError}
            </p>
          )}
        </form>
      )}
    </Modal>
  );
}

const addressOf = (values: Record<string, string>): AddressValue => ({
  province_id: values.province_id ?? "",
  district_id: values.district_id ?? "",
  municipality_id: values.municipality_id ?? "",
  ward_no: values.ward_no ?? "",
  tole: values.tole ?? "",
});

function Section({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <fieldset className="grid gap-3 border-t border-line pt-3 sm:grid-cols-2">
      <legend className="pr-2 text-sm font-medium text-ink-muted">{title}</legend>
      {children}
    </fieldset>
  );
}

function GuardianEditor({
  index,
  fields,
  values,
  errors,
  onChange,
  onRemove,
}: {
  index: number;
  fields: readonly ConfiguredField[];
  values: Record<string, string>;
  errors: Record<string, string>;
  onChange: (values: Record<string, string>) => void;
  onRemove: () => void;
}) {
  const errorOf = (key: string) => errors[`guardians.${index}.${key}`];
  return (
    <div className="grid gap-3 rounded border border-line p-3 sm:col-span-2 sm:grid-cols-2">
      <div className="flex items-center justify-between sm:col-span-2">
        <span className="text-sm font-medium">Guardian {index + 1}</span>
        <Button
          variant="ghost"
          size="sm"
          onClick={onRemove}
          aria-label={`Remove guardian ${index + 1}`}
        >
          <Trash2 className="size-4" aria-hidden />
          Remove
        </Button>
      </div>
      {fields.map((field) =>
        field.type === "address" ? (
          <AddressPicker
            key={field.key}
            label={field.label}
            required={field.required}
            value={addressOf(values)}
            errors={{}}
            onChange={(address) => onChange({ ...values, ...address })}
          />
        ) : (
          <ConfiguredInput
            key={field.key}
            field={field}
            value={values[field.key] ?? ""}
            error={errorOf(field.key)}
            onChange={(value) => onChange({ ...values, [field.key]: value })}
          />
        ),
      )}
    </div>
  );
}
