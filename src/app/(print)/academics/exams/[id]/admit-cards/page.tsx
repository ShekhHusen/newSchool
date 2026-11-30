import Link from "@/components/ui/app-link";
import { redirect } from "next/navigation";
import { z } from "zod";
import { PrintButton } from "@/components/money/print-button";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { cardPages, type AdmitCard, type AdmitCardBatch } from "@/modules/exams/numbers";
import { admitCards } from "@/modules/exams/server/numbers";
import { bsDate } from "@/modules/exams/schemas";
import { getSchool } from "@/modules/organization/server/school";
import type { SchoolProfile } from "@/modules/organization/schemas";

export const metadata = { title: "Admit cards · SchoolFlow" };
export const dynamic = "force-dynamic";
const CHUNK = 200;

/**
 * Admit cards of an exam (GRADING §5, D-108): A4 for a laser printer, one student per
 * card, 1 or 2 cards per page, 200 cards per part. Owner and Manager (module guard and
 * the database both check). Only the fields of GRADING §5; one full name.
 */
export default async function AdmitCardsPage({
  params,
  searchParams,
}: {
  params: Promise<{ id: string }>;
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const id = z.uuid().safeParse((await params).id);
  const query = await searchParams;
  const sectionId = z.uuid().safeParse(query.sectionId);
  const perPage = query.perPage === "1" ? 1 : 2;
  const chunk = Math.max(0, Number(query.chunk) || 0);
  if (!id.success) return <p>This exam was not found.</p>;
  const [batch, school] = await Promise.all([
    admitCards(supabase, id.data, {
      sectionId: sectionId.success ? sectionId.data : undefined,
      offset: chunk * CHUNK,
      limit: CHUNK,
    }),
    getSchool(supabase),
  ]);
  if (!batch || !school) return <p>This exam was not found.</p>;
  if (batch.total === 0) {
    return <p>No admit cards: generate the symbol numbers of this exam first.</p>;
  }
  const parts = Math.ceil(batch.total / CHUNK);
  const next = new URLSearchParams({ perPage: String(perPage), chunk: String(chunk + 1) });
  if (sectionId.success) next.set("sectionId", sectionId.data);
  return (
    <div>
      <div className="mb-3 flex items-center justify-between gap-2 print:hidden">
        <p className="text-sm">
          {batch.total} cards · {perPage} per page · part {chunk + 1} of {parts}
          {chunk + 1 < parts && (
            <>
              {" · "}
              <Link className="text-primary underline" href={`?${next.toString()}`}>
                Next part
              </Link>
            </>
          )}
        </p>
        <PrintButton />
      </div>
      {cardPages(batch.rows, perPage).map((cards, index) => (
        <div
          key={index}
          className="mb-6 flex flex-col gap-4 print:mb-0 print:h-screen print:break-after-page"
        >
          {cards.map((card) => (
            <Card key={card.symbol_no} card={card} batch={batch} school={school} />
          ))}
        </div>
      ))}
    </div>
  );
}

function Card({
  card,
  batch,
  school,
}: {
  card: AdmitCard;
  batch: AdmitCardBatch;
  school: SchoolProfile;
}) {
  const signature = school.imageUrls.signature_path;
  return (
    <section className="flex flex-1 flex-col gap-3 border border-line-strong p-5 text-sm">
      <header className="border-b border-line pb-2 text-center">
        <p className="text-lg font-semibold">{school.name}</p>
        {school.address && <p>{school.address}</p>}
        {school.phone && <p>Phone: {school.phone}</p>}
        {school.established_year && <p>Estd. {school.established_year}</p>}
        <p className="mt-1 font-medium">
          Admit Card · {batch.exam.name} · Academic year {batch.exam.year_label}
        </p>
        <p className="text-xs text-ink-muted">
          {bsDate(batch.exam.start_date)} – {bsDate(batch.exam.end_date)}
        </p>
      </header>
      <dl className="grid grid-cols-3 gap-x-3 gap-y-2">
        <dt className="text-ink-muted">Student name</dt>
        <dd className="col-span-2 font-medium">{card.full_name}</dd>
        <dt className="text-ink-muted">Symbol no.</dt>
        <dd className="col-span-2 font-semibold">{card.symbol_no}</dd>
        <dt className="text-ink-muted">Class and section</dt>
        <dd className="col-span-2">
          {batch.exam.class_name}
          {card.section_name ? ` · ${card.section_name}` : ""}
        </dd>
        <dt className="text-ink-muted">Roll no.</dt>
        <dd className="col-span-2">{card.roll_no ?? "—"}</dd>
      </dl>
      {batch.instructions && (
        <div>
          <p className="font-medium">Instructions</p>
          <p className="whitespace-pre-line">{batch.instructions}</p>
        </div>
      )}
      <footer className="mt-auto flex justify-end pt-4">
        <div className="flex w-48 flex-col items-center gap-1">
          {signature ? (
            // eslint-disable-next-line @next/next/no-img-element -- signed URL from private storage
            <img src={signature} alt="Principal signature" className="h-10 object-contain" />
          ) : (
            <span className="h-10" />
          )}
          <span className="w-full border-t border-ink pt-1 text-center">
            {school.principal_name ?? "Principal"}
          </span>
          <span className="text-xs text-ink-muted">Principal</span>
        </div>
      </footer>
    </section>
  );
}
