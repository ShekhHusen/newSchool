import Link from "@/components/ui/app-link";
import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { PRINT_DIALOG, PRINT_LAYOUTS } from "@/modules/print-test/layouts";

export const metadata = { title: "Print Test · SchoolFlow" };
export const dynamic = "force-dynamic";

/** T7.5 (D-143): what to print on the school's A4 laser printer and how; Owner, Manager, Accountant. */
export default async function PrintTestPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <div className="flex flex-col gap-4">
      <div>
        <h1 className="text-xl font-semibold">Print Test</h1>
        <p className="text-sm text-ink-muted">
          Before go-live the accountant prints each layout on the school&apos;s laser printer and signs the sheet.
        </p>
      </div>
      <div className="flex flex-wrap gap-2">
        <Link
          href="/admin/print-test/sheet"
          target="_blank"
          className="inline-flex h-row items-center rounded bg-primary px-3 text-sm font-medium text-on-primary"
        >
          1. Printer test sheet
        </Link>
        <Link
          href="/admin/print-test/sign-off"
          target="_blank"
          className="inline-flex h-row items-center rounded border border-line-strong bg-surface px-3 text-sm font-medium"
        >
          2. Sign-off sheet
        </Link>
      </div>
      <section className="rounded border border-line bg-surface p-3 text-sm">
        <h2 className="font-medium">Print dialog settings (Chrome or Edge)</h2>
        <ul className="mt-1 list-disc pl-5">
          {PRINT_DIALOG.map((line) => (
            <li key={line}>{line}</li>
          ))}
        </ul>
      </section>
      <section className="flex flex-col gap-2">
        <h2 className="font-medium">Layouts</h2>
        <ol className="flex flex-col gap-2 text-sm">
          {PRINT_LAYOUTS.map((layout) => (
            <li key={layout.key} className="rounded border border-line bg-surface p-3">
              <p className="font-medium">
                {layout.label}
                {!layout.required && <span className="text-ink-muted"> · when first used</span>}
              </p>
              <p className="text-ink-muted">{layout.open}</p>
              <p>{layout.check}</p>
            </li>
          ))}
        </ol>
      </section>
    </div>
  );
}
