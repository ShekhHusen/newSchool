import { PendingSyncPage } from "./pending-sync-page";

export const metadata = { title: "Pending Sync · SchoolFlow" };

/** Pending Sync (DESIGN §8, T2.2b): attendance saved on this device and its sync state. */
export default function Page() {
  return <PendingSyncPage />;
}
