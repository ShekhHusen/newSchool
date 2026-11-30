"use client";

import { useRef, useState } from "react";
import { ImagePlus, X } from "lucide-react";
import { Button } from "@/components/ui/button";
import { ApiError, apiFetch } from "@/lib/api-fetch";

/** PNG/JPG, 2 MB (D-051); the bucket enforces the same limits. */
const IMAGE_MAX_BYTES = 2 * 1024 * 1024;

/**
 * Image field (school logo, stamp, signature; employee photo): PNG/JPG up to 2 MB.
 * Asks `uploadEndpoint` for a one-time signed URL in the school's private folder,
 * uploads to it and hands the new path to the form (saved with the form's Save).
 */
export function ImageField({
  label,
  uploadEndpoint,
  uploadBody = {},
  previewUrl,
  disabled,
  onUploaded,
  onCleared,
}: {
  label: string;
  /** POST endpoint answering `{ data: { path, signedUrl } }`. */
  uploadEndpoint: string;
  /** Extra JSON for that endpoint, e.g. `{ kind: "logo" }`. */
  uploadBody?: Record<string, string>;
  previewUrl: string | null;
  disabled: boolean;
  onUploaded: (path: string, localUrl: string) => void;
  onCleared: () => void;
}) {
  const input = useRef<HTMLInputElement>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function upload(file: File) {
    setError(null);
    if (!["image/png", "image/jpeg"].includes(file.type))
      return setError("Use a PNG or JPG image.");
    if (file.size > IMAGE_MAX_BYTES) return setError("The image must be 2 MB or smaller.");
    setBusy(true);
    try {
      const { data } = await apiFetch<{ data: { path: string; signedUrl: string } }>(
        uploadEndpoint,
        { json: { ...uploadBody, contentType: file.type, size: file.size } },
      );
      // Plain PUT to the one-time signed URL (no storage library in the page bundle).
      const response = await fetch(data.signedUrl, {
        method: "PUT",
        headers: { "Content-Type": file.type, "x-upsert": "false" },
        body: file,
      });
      if (!response.ok) throw new Error(`upload failed (${response.status})`);
      onUploaded(data.path, URL.createObjectURL(file));
    } catch (cause) {
      setError(
        cause instanceof ApiError ? cause.message : "Could not upload the image. Try again.",
      );
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="flex flex-col gap-1">
      <span className="text-sm font-medium text-ink">{label}</span>
      <div className="flex items-center gap-2">
        <div className="flex size-16 items-center justify-center overflow-hidden rounded border border-line bg-bg">
          {previewUrl ? (
            // eslint-disable-next-line @next/next/no-img-element -- signed or local preview URL.
            <img src={previewUrl} alt={label} className="max-h-full max-w-full object-contain" />
          ) : (
            <span className="text-xs text-ink-muted">None</span>
          )}
        </div>
        {!disabled && (
          <>
            <Button
              variant="secondary"
              size="sm"
              loading={busy}
              onClick={() => input.current?.click()}
            >
              <ImagePlus className="size-4" aria-hidden />
              {previewUrl ? "Replace" : "Upload"}
            </Button>
            {previewUrl && (
              <Button variant="ghost" size="sm" onClick={onCleared} aria-label={`Remove ${label}`}>
                <X className="size-4" aria-hidden />
              </Button>
            )}
            <input
              ref={input}
              type="file"
              accept="image/png,image/jpeg"
              className="hidden"
              onChange={(event) => {
                const file = event.target.files?.[0];
                event.target.value = "";
                if (file) void upload(file);
              }}
            />
          </>
        )}
      </div>
      <p className={error ? "text-xs text-alert" : "text-xs text-ink-muted"}>
        {error ?? "PNG or JPG, up to 2 MB."}
      </p>
    </div>
  );
}
