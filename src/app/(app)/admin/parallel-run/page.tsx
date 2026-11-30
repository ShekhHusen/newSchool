import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { PARALLEL_REVIEWERS, PARALLEL_WRITERS } from "@/modules/parallel-run/schemas";
import { ParallelRunPage } from "./parallel-run-page";

export const metadata = { title: "Parallel Run · SchoolFlow" };
export const dynamic = "force-dynamic";

/** T7.6 (D-144): the old software and SchoolFlow side by side; Owner, Manager (view), Accountant. */
export default async function Page() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <ParallelRunPage
      canEnter={me.roles.some((role) => PARALLEL_WRITERS.includes(role))}
      canReview={me.roles.some((role) => PARALLEL_REVIEWERS.includes(role))}
    />
  );
}
