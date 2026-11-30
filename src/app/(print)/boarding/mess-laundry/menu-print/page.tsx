import { redirect } from "next/navigation";
import type { SupabaseClient } from "@supabase/supabase-js";
import { PrintButton } from "@/components/money/print-button";
import { adToBs, formatBs, todayAd } from "@/lib/dates-bs";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "@/modules/auth/server/me";
import { MEALS, WEEKDAYS, menuCell } from "@/modules/mess/schemas";

export const metadata = { title: "Weekly menu · SchoolFlow" };
export const dynamic = "force-dynamic";

type Menu = { school_name: string; rows: { weekday: number; meal: string; items: string }[] };

/** A4 landscape-friendly weekly mess menu (T6.3) for the notice board; office and wardens. */
export default async function MenuPrint() {
  const supabase = await createServerSupabase();
  const me = await fetchMe(supabase);
  if (!me) redirect("/login");
  const { data, error } = await (supabase as unknown as SupabaseClient).rpc("mess_menu_get");
  if (error || !data) return <p>You cannot print the menu.</p>;
  const menu = data as Menu;
  const cell = "border border-line-strong px-1 py-1 align-top";
  return (
    <div className="flex flex-col gap-2 text-xs">
      <PrintButton />
      <header className="border-b border-line-strong pb-1">
        <h1 className="text-base font-semibold">{menu.school_name}</h1>
        <p className="text-sm font-medium">Weekly mess menu</p>
      </header>
      <table className="w-full border-collapse">
        <thead>
          <tr>
            <th className={`${cell} text-left`}>Day</th>
            {MEALS.map((meal) => (
              <th key={meal.value} className={`${cell} text-left`}>
                {meal.label}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {WEEKDAYS.map((day, index) => (
            <tr key={day}>
              <td className={`${cell} font-medium`}>{day}</td>
              {MEALS.map((meal) => (
                <td key={meal.value} className={`${cell} whitespace-pre-line`}>
                  {menuCell(menu.rows, index, meal.value)}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
      <footer className="mt-4">Printed on {formatBs(adToBs(todayAd()), "D MMM YYYY")}</footer>
    </div>
  );
}
