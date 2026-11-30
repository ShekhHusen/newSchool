import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { RegisterPage } from "./register-page";

export const metadata = { title: "Attendance Register · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Academics > Attendance Register: monthly register (students; staff for the office). */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  const office = me.roles.some((role) => role !== "teacher");
  return <RegisterPage office={office} />;
}
