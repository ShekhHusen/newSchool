import { notFound } from "next/navigation";
import { isDevelopment } from "@/lib/dev-only";
import { SmsOutbox } from "./sms-outbox";

export const metadata = { title: "Mock SMS outbox · SchoolFlow" };

/** What the MOCK provider "sent", portal codes included (T5.3); development only, Owner. */
export default function Page() {
  if (!isDevelopment()) notFound();
  return <SmsOutbox />;
}
