"use client";

import { useEffect, useRef, useState } from "react";
import { Paperclip } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Modal } from "@/components/ui/modal";
import { useToast } from "@/components/ui/toast";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { shrinkImage } from "@/lib/shrink-image";
import {
  ATTACHMENT_MAX_BYTES,
  ATTACHMENT_TYPES,
  ATTACHMENTS_PER_RECORD,
} from "@/modules/attachments/schemas";

type FileRow = { id: string; file_name: string; size_bytes: number; url: string | null };

/**
 * Files of a purchase or voucher (D-051): images (shrunk in the browser) or PDF, 2 MB
 * each, at most 3. Opened by 5-minute signed links. O/A add and remove; M views.
 */
export function AttachmentsDialog({
  ownerType,
  ownerId,
  title,
  canEdit,
  onClose,
}: {
  ownerType: "purchase" | "voucher";
  ownerId: string | null;
  title: string;
  canEdit: boolean;
  onClose: () => void;
}) {
  const toast = useToast();
  const input = useRef<HTMLInputElement>(null);
  const [rows, setRows] = useState<FileRow[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [version, setVersion] = useState(0);
  const [confirming, setConfirming] = useState<string | null>(null);

  useEffect(() => {
    if (!ownerId) return;
    setError(null);
    apiFetch<{ data: { rows: FileRow[] } }>(
      `/api/v1/attachments?ownerType=${ownerType}&ownerId=${ownerId}`,
    )
      .then((body) => setRows(body.data.rows))
      .catch(() => setError("Could not load the files."));
  }, [ownerType, ownerId, version]);

  async function upload(original: File) {
    setError(null);
    const file = await shrinkImage(original).catch(() => original);
    if (!(ATTACHMENT_TYPES as readonly string[]).includes(file.type))
      return setError("Use a PNG, JPG or PDF file.");
    if (file.size > ATTACHMENT_MAX_BYTES) return setError("A file can be at most 2 MB.");
    setBusy(true);
    try {
      const { data } = await apiFetch<{ data: { path: string; signedUrl: string } }>(
        "/api/v1/attachments/upload-url",
        { json: { ownerType, contentType: file.type, size: file.size } },
      );
      const response = await fetch(data.signedUrl, {
        method: "PUT",
        headers: { "Content-Type": file.type, "x-upsert": "false" },
        body: file,
      });
      if (!response.ok) throw new Error(`upload failed (${response.status})`);
      await apiFetch("/api/v1/attachments", {
        json: {
          ownerType,
          ownerId,
          path: data.path,
          fileName: file.name,
          contentType: file.type,
          size: file.size,
        },
      });
      toast.show("File added.");
      setVersion((value) => value + 1);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not upload the file. Try again.");
    } finally {
      setBusy(false);
    }
  }

  async function remove(row: FileRow) {
    setConfirming(null);
    try {
      await apiFetch(`/api/v1/attachments/${row.id}`, { method: "DELETE" });
      setVersion((value) => value + 1);
    } catch (cause) {
      setError(cause instanceof ApiError ? cause.message : "Could not remove the file.");
    }
  }

  return (
    <Modal open={ownerId !== null} onClose={onClose} title={title}>
      <div className="flex flex-col gap-2">
        {rows.length === 0 && <p className="text-sm text-ink-muted">No files yet.</p>}
        <ul className="flex flex-col gap-1">
          {rows.map((row) => (
            <li key={row.id} className="flex items-center justify-between gap-2 text-sm">
              {row.url ? (
                <a
                  className="text-primary underline"
                  href={row.url}
                  target="_blank"
                  rel="noreferrer"
                >
                  {row.file_name}
                </a>
              ) : (
                <span>{row.file_name}</span>
              )}
              <span className="text-ink-muted">{Math.ceil(row.size_bytes / 1024)} KB</span>
              {canEdit &&
                (confirming === row.id ? (
                  <span className="flex gap-1">
                    <Button size="sm" variant="danger" onClick={() => remove(row)}>
                      Remove
                    </Button>
                    <Button size="sm" variant="ghost" onClick={() => setConfirming(null)}>
                      Keep
                    </Button>
                  </span>
                ) : (
                  <Button size="sm" variant="ghost" onClick={() => setConfirming(row.id)}>
                    Remove…
                  </Button>
                ))}
            </li>
          ))}
        </ul>
        {error && (
          <p role="alert" className="text-sm text-alert">
            {error}
          </p>
        )}
        {canEdit && rows.length < ATTACHMENTS_PER_RECORD && (
          <>
            <input
              ref={input}
              type="file"
              className="hidden"
              accept={ATTACHMENT_TYPES.join(",")}
              onChange={(event) => {
                const file = event.target.files?.[0];
                event.target.value = "";
                if (file) void upload(file);
              }}
            />
            <div>
              <Button
                size="sm"
                variant="secondary"
                loading={busy}
                onClick={() => input.current?.click()}
              >
                <Paperclip className="size-4" aria-hidden />
                Add file
              </Button>
            </div>
            <p className="text-xs text-ink-muted">PNG, JPG or PDF, up to 2 MB, at most 3 files.</p>
          </>
        )}
      </div>
    </Modal>
  );
}
