import { redirect } from "next/navigation";
import { currentMe } from "@/modules/auth/server/current-me";
import { SettingsForm } from "./settings-form";
import { SettingsTabs } from "./settings-tabs";

export const metadata = { title: "Settings · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Settings (ARCHITECTURE §13): Owner edits, Manager views. */
export default async function SettingsPage() {
  const me = await currentMe();
  if (!me) redirect("/login");
  return (
    <>
      <SettingsTabs active="general" />
      <SettingsForm canEdit={me.roles.includes("owner")} />
    </>
  );
}
