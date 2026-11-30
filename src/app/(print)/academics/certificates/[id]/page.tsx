import { redirect } from "next/navigation";
import { z } from "zod";
import { PrintButton } from "@/components/money/print-button";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { printCertificate } from "@/modules/certificates/server/certificates";
import { bsDate } from "@/modules/exams/schemas";
import { getSchool } from "@/modules/organization/server/school";

export const metadata = { title: "Certificate · SchoolFlow" };
export const dynamic = "force-dynamic";

/** A4 character certificate or TC (T3.7). Each open is a print; reprints are counted and audited. */
export default async function CertificatePrintPage({
  params,
}: {
  params: Promise<{ id: string }>;
}) {
  const supabase = await createServerSupabase();
  if (!(await fetchMe(supabase))) redirect("/login");
  const id = z.uuid().safeParse((await params).id);
  if (!id.success) return <p>This certificate was not found.</p>;
  const [cert, school] = await Promise.all([
    printCertificate(supabase, id.data),
    getSchool(supabase),
  ]);
  if (!cert) return <p>This certificate was not found.</p>;
  const s = cert.snapshot;
  const tc = cert.kind === "transfer";
  const signature = school?.imageUrls.signature_path ?? null;
  const text = (key: string) =>
    s[key] === null || s[key] === undefined || s[key] === "" ? null : String(s[key]);
  const parent = [
    text("father_name") && `son/daughter of ${text("father_name")}`,
    text("mother_name") && `and ${text("mother_name")}`,
  ]
    .filter(Boolean)
    .join(" ");
  return (
    <div>
      <PrintButton />
      <section className="flex min-h-screen flex-col gap-6 border border-line-strong p-10 text-sm print:border-0 print:p-6">
        <header className="text-center">
          <p className="text-xl font-semibold">{cert.school.name}</p>
          {cert.school.address && <p>{cert.school.address}</p>}
          <p>
            {[
              cert.school.phone && `Phone: ${cert.school.phone}`,
              cert.school.registration_no && `Reg. no.: ${cert.school.registration_no}`,
              school?.established_year && `Estd. ${school.established_year}`,
            ]
              .filter(Boolean)
              .join(" · ")}
          </p>
          <p className="mt-4 text-lg font-semibold underline">
            {tc ? "Transfer Certificate" : "Character Certificate"}
          </p>
        </header>
        <div className="flex justify-between">
          <span>No.: {cert.certificate_no}</span>
          <span>Date: {bsDate(cert.issued_on)}</span>
        </div>
        {cert.status === "void" && <p className="text-center font-semibold text-alert">VOID</p>}
        <p className="leading-loose">
          This is to certify that <strong>{text("full_name")}</strong>
          {parent ? `, ${parent},` : ""} student number {text("student_no")}
          {text("date_of_birth") ? `, born on ${bsDate(text("date_of_birth"))}` : ""}, was a student
          of this school
          {text("joined_on") ? ` from ${bsDate(text("joined_on"))}` : ""}
          {tc && text("date_of_leaving") ? ` to ${bsDate(text("date_of_leaving"))}` : ""}, studying
          in {text("last_class_attended") ?? text("class_name")}
          {text("section_name") ? ` section ${text("section_name")}` : ""}.
          {text("conduct_remark")
            ? ` During this period the student's conduct was ${text("conduct_remark")}.`
            : ""}
          {tc && text("reason_for_leaving")
            ? ` Reason for leaving: ${text("reason_for_leaving")}.`
            : ""}
          {text("purpose") ? ` This certificate is issued for ${text("purpose")}.` : ""}
        </p>
        <p>We wish the student every success.</p>
        <footer className="mt-auto flex items-end justify-between pt-16">
          <span className="text-xs text-ink-muted">
            {cert.print_no > 1 ? `Reprint ${cert.print_no - 1}` : ""}
          </span>
          <div className="flex w-48 flex-col items-center gap-1">
            {signature ? (
              // eslint-disable-next-line @next/next/no-img-element -- signed URL from private storage
              <img src={signature} alt="Principal signature" className="h-12 object-contain" />
            ) : (
              <span className="h-12" />
            )}
            <span className="w-full border-t border-ink pt-1 text-center">
              {cert.school.principal_name ?? "Principal"}
            </span>
            <span className="text-xs text-ink-muted">
              {cert.school.principal_designation ?? "Principal"}
            </span>
          </div>
        </footer>
      </section>
    </div>
  );
}
