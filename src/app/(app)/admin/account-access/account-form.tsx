"use client";

import { useEffect, useState, type FormEvent } from "react";
import { ConfiguredInput } from "@/components/form-config/configured-input";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Modal } from "@/components/ui/modal";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { ROLES, type Role } from "@/lib/roles";
import { ROLE_LABELS } from "@/modules/accounts/account-service";
import type { AccountRow } from "@/modules/accounts/schemas";
import type { ConfiguredField } from "@/modules/form-config/field-config";

type Values = { username: string; fullName: string; email: string; phone: string; roles: Role[] };
const EMPTY: Values = { username: "", fullName: "", email: "", phone: "", roles: [] };

/** Create or edit a login. The username is fixed after creation (it is the login). */
export function AccountForm({
  open,
  account,
  phoneField,
  onClose,
  onCreated,
  onSaved,
}: {
  open: boolean;
  /** null = new user. */
  account: AccountRow | null;
  /** The Phone field after Configure; null when hidden. */
  phoneField: ConfiguredField | null;
  onClose: () => void;
  onCreated: (username: string, temporaryPassword: string) => void;
  onSaved: () => void;
}) {
  const [values, setValues] = useState<Values>(EMPTY);
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [formError, setFormError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    if (!open) return;
    setErrors({});
    setFormError(null);
    setValues(
      account
        ? {
            username: account.username,
            fullName: account.fullName,
            email: account.email ?? "",
            phone: account.phone ?? "",
            roles: account.roles,
          }
        : EMPTY,
    );
  }, [open, account]);

  const set = <K extends keyof Values>(key: K, value: Values[K]) =>
    setValues((current) => ({ ...current, [key]: value }));
  const toggleRole = (role: Role) =>
    set(
      "roles",
      values.roles.includes(role)
        ? values.roles.filter((r) => r !== role)
        : [...values.roles, role],
    );

  async function submit(event: FormEvent) {
    event.preventDefault();
    setSaving(true);
    setErrors({});
    setFormError(null);
    const body = {
      ...(account ? {} : { username: values.username }),
      fullName: values.fullName,
      email: values.email,
      ...(phoneField ? { phone: values.phone } : {}),
      roles: values.roles,
    };
    try {
      if (account) {
        await apiFetch(`/api/v1/users/${account.userId}`, { method: "PATCH", json: body });
        onSaved();
      } else {
        const result = await apiFetch<{ data: { temporaryPassword: string } }>("/api/v1/users", {
          json: body,
        });
        onCreated(values.username.trim().toLowerCase(), result.data.temporaryPassword);
      }
    } catch (cause) {
      if (cause instanceof ApiError && cause.details.length > 0) {
        setErrors(Object.fromEntries(cause.details.map((d) => [d.path || "form", d.issue])));
      }
      setFormError(cause instanceof ApiError ? cause.message : "Could not save. Try again.");
    } finally {
      setSaving(false);
    }
  }

  const ownerChosen = values.roles.includes("owner");
  return (
    <Modal
      open={open}
      onClose={onClose}
      dismissible={!saving}
      title={account ? `Edit ${account.username}` : "New user"}
      size="lg"
      footer={
        <>
          <Button variant="secondary" onClick={onClose} disabled={saving}>
            Cancel
          </Button>
          <Button type="submit" form="account-form" loading={saving}>
            {account ? "Save" : "Create user"}
          </Button>
        </>
      }
    >
      <form id="account-form" onSubmit={submit} className="grid gap-3 sm:grid-cols-2" noValidate>
        <Input
          label="Username"
          value={values.username}
          onChange={(event) => set("username", event.target.value)}
          disabled={account !== null}
          hint={account ? "The username cannot change." : "Used to sign in. Lowercase, no spaces."}
          error={errors.username}
          autoCapitalize="none"
          spellCheck={false}
          required
          autoFocus={!account}
        />
        <Input
          label="Full name"
          value={values.fullName}
          onChange={(event) => set("fullName", event.target.value)}
          error={errors.fullName}
          required
        />
        <Input
          label="Email"
          type="email"
          value={values.email}
          onChange={(event) => set("email", event.target.value)}
          error={errors.email}
          required={ownerChosen}
          hint={
            ownerChosen
              ? "Required for an Owner."
              : "Optional. Without an email the user signs in with the username and asks the Owner to reset the password."
          }
        />
        {phoneField && (
          <ConfiguredInput
            field={phoneField}
            value={values.phone}
            error={errors.phone}
            onChange={(value) => set("phone", value)}
          />
        )}
        <fieldset className="sm:col-span-2">
          <legend className="mb-1 text-sm font-medium text-ink">
            Roles<span className="text-alert"> *</span>
          </legend>
          <div className="flex flex-wrap gap-x-4 gap-y-2">
            {ROLES.map((role) => (
              <label key={role} className="flex items-center gap-2 text-sm">
                <input
                  type="checkbox"
                  className="size-4 accent-primary"
                  checked={values.roles.includes(role)}
                  onChange={() => toggleRole(role)}
                />
                {ROLE_LABELS[role]}
              </label>
            ))}
          </div>
          {errors.roles && <p className="mt-1 text-xs text-alert">{errors.roles}</p>}
        </fieldset>
        {formError && (
          <p role="alert" className="text-sm text-alert sm:col-span-2">
            {formError}
          </p>
        )}
      </form>
    </Modal>
  );
}
