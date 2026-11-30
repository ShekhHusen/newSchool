"use client";

import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import type { AttendanceType } from "@/modules/attendance/schemas";

/**
 * Status popup (D-054): choose a type; Present closes with OK, any other type shows the
 * remark box first (when the school has the remark field on).
 */
export function StatusPopup({
  open,
  title,
  types,
  labelOf,
  current,
  currentRemark,
  remarkOn,
  onClose,
  onSave,
}: {
  open: boolean;
  title: string;
  types: readonly AttendanceType[];
  labelOf: (type: AttendanceType) => string;
  current: string | null;
  currentRemark: string | null;
  remarkOn: boolean;
  onClose: () => void;
  onSave: (type: AttendanceType, remark: string) => void;
}) {
  const [picked, setPicked] = useState<string | null>(current);
  const [remark, setRemark] = useState(currentRemark ?? "");
  const type = types.find((item) => item.id === picked) ?? null;
  const needsRemark = remarkOn && type !== null && type.code !== "P";
  return (
    <Modal
      open={open}
      onClose={onClose}
      title={title}
      footer={
        <>
          <Button variant="secondary" onClick={onClose}>
            Cancel
          </Button>
          <Button disabled={!type} onClick={() => type && onSave(type, remark)}>
            OK
          </Button>
        </>
      }
    >
      <div className="flex flex-col gap-2" role="radiogroup" aria-label="Status">
        {types.map((item) => (
          <label
            key={item.id}
            className="flex h-tap cursor-pointer items-center gap-3 rounded border border-line px-3"
          >
            <input
              type="radio"
              name="attendance-status"
              checked={picked === item.id}
              onChange={() => setPicked(item.id)}
            />
            <span className="font-medium">{labelOf(item)}</span>
          </label>
        ))}
        {needsRemark && (
          <label className="mt-1 flex flex-col gap-1 text-sm">
            <span className="font-medium">Remarks</span>
            <textarea
              className="rounded border border-line-strong bg-surface p-2"
              rows={2}
              maxLength={200}
              value={remark}
              onChange={(event) => setRemark(event.target.value)}
            />
          </label>
        )}
      </div>
    </Modal>
  );
}
