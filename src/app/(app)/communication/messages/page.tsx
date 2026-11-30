import { Suspense } from "react";
import { MessagesPage } from "./messages-page";

export const metadata = { title: "Messages · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Communication > Messages (T5.2): announcements by SMS, history, do-not-SMS list (O, M). */
export default function Page() {
  return (
    <Suspense>
      <MessagesPage />
    </Suspense>
  );
}
