import { SmsSettingsPage } from "./sms-settings-page";

export const metadata = { title: "SMS Settings · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Administration > SMS Settings (D-016): Owner only (menu, middleware, API, database). */
export default function Page() {
  return <SmsSettingsPage />;
}
