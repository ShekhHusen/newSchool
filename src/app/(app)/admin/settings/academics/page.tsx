import { SettingsTabs } from "../settings-tabs";
import { GradingSettingsPage } from "./grading-settings";

export const metadata = { title: "Academic settings · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Settings > Academics (GRADING.md §1-§2): Owner and Manager; others get 403 (module guard). */
export default function AcademicSettingsPage() {
  return (
    <>
      <SettingsTabs active="academics" />
      <GradingSettingsPage />
    </>
  );
}
