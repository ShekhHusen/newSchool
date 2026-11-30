import { Suspense } from "react";
import { MyAccountPage } from "./my-account-page";

export const metadata = { title: "My Account · SchoolFlow" };

/** My Account (FR-54): everyone sees only their own salary, advances and ledger. */
export default function Page() {
  return (
    <Suspense>
      <MyAccountPage />
    </Suspense>
  );
}
