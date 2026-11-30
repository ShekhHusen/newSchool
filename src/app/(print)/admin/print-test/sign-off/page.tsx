import { redirect } from "next/navigation";
import { PrintButton } from "@/components/money/print-button";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { PRINT_DIALOG, PRINT_LAYOUTS } from "@/modules/print-test/layouts";

export const metadata = { title: "Print sign-off · SchoolFlow" };
export const dynamic = "force-dynamic";

function Rows({ required }: { required: boolean }) {
  const rows = PRINT_LAYOUTS.filter((layout) => layout.required === required);
  return (
    <table className="w-full border-collapse text-xs">
      <thead>
        <tr className="text-left">
          <th className="w-6 border border-line-strong px-1 py-0.5">#</th>
          <th className="border border-line-strong px-1 py-0.5">Layout and what to check</th>
          <th className="w-12 border border-line-strong px-1 py-0.5 text-center">OK</th>
          <th className="w-16 border border-line-strong px-1 py-0.5 text-center">Change</th>
          <th className="w-40 border border-line-strong px-1 py-0.5">Note</th>
        </tr>
      </thead>
      <tbody>
        {rows.map((layout, index) => (
          <tr key={layout.key}>
            <td className="border border-line-strong px-1 py-1 align-top">{index + 1}</td>
            <td className="border border-line-strong px-1 py-1 align-top">
              <p className="font-medium">{layout.label}</p>
              <p className="text-ink-muted">{layout.open}</p>
              <p>{layout.check}</p>
            </td>
            <td className="border border-line-strong px-1 py-1 text-center align-middle"><span className="inline-block size-4 border border-ink" aria-label="tick box" /></td>
            <td className="border border-line-strong px-1 py-1 text-center align-middle"><span className="inline-block size-4 border border-ink" aria-label="tick box" /></td>
            <td className="border border-line-strong px-1 py-1" />
          </tr>
        ))}
      </tbody>
    </table>
  );
}

/** T7.5 (D-143): the accountant's sign-off of every A4 layout on the school's laser printer. */
export default async function PrintSignOff() {
  const me = await fetchMe(await createServerSupabase());
  if (!me) redirect("/login");
  return (
    <div className="flex flex-col gap-3 text-sm">
      <PrintButton />
      <header>
        <h1 className="text-lg font-semibold">{me.school.name} · A4 print sign-off</h1>
        <p>
          Print each layout on the school&apos;s laser printer with the dialog settings below, check it
          on the paper, tick OK or Change and write what must change.
        </p>
        <p className="text-ink-muted">{PRINT_DIALOG.join(" · ")}</p>
      </header>
      <h2 className="font-semibold">Must be signed off before go-live</h2>
      <Rows required />
      <h2 className="font-semibold">Check the first time each is used</h2>
      <Rows required={false} />
      <footer className="mt-4 grid break-inside-avoid grid-cols-2 gap-6 pt-4">
        <p>Printer model: ____________________</p>
        <p>Browser and version: ____________________</p>
        <p>Accountant: ____________________ Signature: __________</p>
        <p>Date: ____________________</p>
        <p>Owner: ____________________ Signature: __________</p>
        <p>Date: ____________________</p>
      </footer>
    </div>
  );
}
