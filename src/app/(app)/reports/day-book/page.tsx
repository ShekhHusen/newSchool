import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { DayBook } from "./day-book";

export const metadata = { title: "Day Book · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Day Book (O/A; Manager views) with day closing (O/A) and reopen (Owner). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <DayBook
      canClose={me.roles.includes("owner") || me.roles.includes("accountant")}
      canReopen={me.roles.includes("owner")}
      preparedBy={me.fullName}
    />
  );
}
