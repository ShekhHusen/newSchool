import { notFound } from "next/navigation";
import { ComingSoon } from "@/components/ui/coming-soon";
import { comingSoonModuleAt } from "@/config/modules";

/** Boarding modules marked coming_soon in the registry show "Updated soon" (D-011). */
export default async function BoardingModulePage({
  params,
}: {
  params: Promise<{ module: string }>;
}) {
  const { module } = await params;
  const entry = comingSoonModuleAt(`/boarding/${module}`);
  if (!entry) notFound();
  return <ComingSoon moduleName={entry.label} />;
}
