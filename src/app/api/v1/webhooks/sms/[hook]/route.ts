import { NextResponse, type NextRequest } from "next/server";
import { z } from "zod";
import { apiError } from "@/lib/errors";
import { NO_STORE, write } from "@/modules/sms/server/db";
import { openSecret, webhookContext } from "@/modules/sms/server/secret-box";
import { SIGNATURE_HEADER, TIMESTAMP_HEADER, verifyWebhook } from "@/modules/sms/server/webhook";

export const dynamic = "force-dynamic";

const reportSchema = z.object({
  ref: z.string().trim().min(1).max(200),
  status: z.enum(["sent", "delivered", "failed"]),
  error: z.string().max(300).optional(),
});

const refused = () => apiError("UNAUTHENTICATED", "Signature not valid.");

/**
 * POST /api/v1/webhooks/sms/:hook — delivery report from the provider. `hook` is the
 * school's webhook id (Settings > SMS). Signed with the school's webhook secret
 * (X-SMS-Timestamp, X-SMS-Signature); a bad signature or a report outside the 5-minute
 * window is refused (401). Body `{ ref, status: sent|delivered|failed, error? }`; the
 * status only moves forward.
 */
export async function POST(request: NextRequest, context: { params: Promise<{ hook: string }> }) {
  const { hook } = await context.params;
  if (!z.uuid().safeParse(hook).success) return refused();
  const raw = await request.text();
  if (raw.length > 10_000) return apiError("VALIDATION_ERROR", "The report is too large.");
  try {
    const found = await write<{ school_id: string; secret_enc: string } | null>(
      "sms_webhook_lookup",
      {
        p_hook: hook,
      },
    );
    if (!found) return refused();
    let secret: string;
    try {
      secret = openSecret(found.secret_enc, webhookContext(found.school_id));
    } catch {
      return refused();
    }
    const check = verifyWebhook({
      secret,
      timestamp: request.headers.get(TIMESTAMP_HEADER),
      signature: request.headers.get(SIGNATURE_HEADER),
      body: raw,
      nowSeconds: Math.floor(Date.now() / 1000),
    });
    if (check === "stale")
      return apiError("UNAUTHENTICATED", "The report is too old (replay refused).");
    if (check !== "ok") return refused();
    let json: unknown;
    try {
      json = JSON.parse(raw);
    } catch {
      return apiError("VALIDATION_ERROR", "The report is not JSON.");
    }
    const report = reportSchema.safeParse(json);
    if (!report.success) return apiError("VALIDATION_ERROR", "Send { ref, status }.");
    const result = await write<string>("sms_status_report", {
      p_school: found.school_id,
      p_ref: report.data.ref,
      p_status: report.data.status,
      p_error: report.data.error ?? null,
    });
    return NextResponse.json({ data: { result } }, { headers: NO_STORE });
  } catch {
    console.error("sms webhook failed");
    return apiError("INTERNAL", "Could not store the report.");
  }
}
