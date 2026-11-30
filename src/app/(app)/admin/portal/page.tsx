import { PortalSettingsPage } from "./portal-settings-page";

export const metadata = { title: "Parent Portal Settings · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Administration > Parent Portal (T5.3): Owner only. */
export default function Page() {
  return <PortalSettingsPage />;
}
