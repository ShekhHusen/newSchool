import { MarksEntryPage } from "./marks-entry-page";

export const metadata = { title: "Marks Entry · SchoolFlow" };
export const dynamic = "force-dynamic";

/**
 * Marks entry (T3.4): Teachers for the subjects they teach, Owner and Manager for any.
 * The database checks the scope on every read and save.
 */
export default async function MarksRoute({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | undefined>>;
}) {
  const query = await searchParams;
  return <MarksEntryPage examSubjectId={query.es ?? null} sectionId={query.section ?? null} />;
}
