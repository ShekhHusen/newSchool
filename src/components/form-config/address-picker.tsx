"use client";

import { useEffect, useState } from "react";
import { Input } from "@/components/ui/input";
import { Select, type SelectOption } from "@/components/ui/select";
import { apiFetch } from "@/lib/api-fetch";

export type AddressValue = {
  province_id: string;
  district_id: string;
  municipality_id: string;
  ward_no: string;
  tole: string;
};

export const EMPTY_ADDRESS: AddressValue = {
  province_id: "",
  district_id: "",
  municipality_id: "",
  ward_no: "",
  tole: "",
};

function useLookup(kind: "provinces" | "districts" | "municipalities", parent: string | null) {
  const [options, setOptions] = useState<SelectOption[]>([]);
  useEffect(() => {
    if (kind !== "provinces" && !parent) {
      setOptions([]);
      return;
    }
    const controller = new AbortController();
    const query = parent ? `?parent=${encodeURIComponent(parent)}` : "";
    apiFetch<{ data: { rows: SelectOption[] } }>(`/api/v1/lookups/${kind}${query}`, {
      signal: controller.signal,
    })
      .then((body) => setOptions(body.data.rows))
      .catch(() => {
        if (!controller.signal.aborted) setOptions([]);
      });
    return () => controller.abort();
  }, [kind, parent]);
  return options;
}

/**
 * Address down to municipality (T1.6): province, district and municipality from the
 * official lookups, ward and tole typed. Changing a level clears the levels below.
 * Used by employees now and by students and guardians in T1.8.
 */
export function AddressPicker({
  label,
  value,
  onChange,
  required,
  disabled,
  errors = {},
}: {
  label: string;
  value: AddressValue;
  onChange: (value: AddressValue) => void;
  required?: boolean;
  disabled?: boolean;
  errors?: Partial<Record<keyof AddressValue, string>>;
}) {
  const provinces = useLookup("provinces", null);
  const districts = useLookup("districts", value.province_id || null);
  const municipalities = useLookup("municipalities", value.district_id || null);
  const set = (patch: Partial<AddressValue>) => onChange({ ...value, ...patch });

  return (
    <fieldset className="grid gap-3 sm:col-span-2 sm:grid-cols-3" disabled={disabled}>
      <legend className="mb-1 text-sm font-medium text-ink">
        {label}
        {required && <span className="text-alert"> *</span>}
      </legend>
      <Select
        label="Province"
        value={value.province_id}
        options={provinces}
        placeholder="Choose…"
        required={required}
        error={errors.province_id}
        onChange={(event) =>
          set({ province_id: event.target.value, district_id: "", municipality_id: "" })
        }
      />
      <Select
        label="District"
        value={value.district_id}
        options={districts}
        placeholder={value.province_id ? "Choose…" : "Choose the province first"}
        required={required}
        error={errors.district_id}
        onChange={(event) => set({ district_id: event.target.value, municipality_id: "" })}
      />
      <Select
        label="Municipality / rural municipality"
        value={value.municipality_id}
        options={municipalities}
        placeholder={
          !value.district_id
            ? "Choose the district first"
            : municipalities.length === 0
              ? "List not loaded yet"
              : "Choose…"
        }
        required={required}
        error={errors.municipality_id}
        onChange={(event) => set({ municipality_id: event.target.value })}
      />
      <Input
        label="Ward no."
        type="number"
        inputMode="numeric"
        min={1}
        max={35}
        value={value.ward_no}
        error={errors.ward_no}
        onChange={(event) => set({ ward_no: event.target.value })}
      />
      <Input
        label="Tole"
        className="sm:col-span-2"
        maxLength={100}
        value={value.tole}
        error={errors.tole}
        onChange={(event) => set({ tole: event.target.value })}
      />
    </fieldset>
  );
}
