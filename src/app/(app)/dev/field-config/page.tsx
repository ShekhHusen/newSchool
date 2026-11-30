import { notFound } from "next/navigation";
import { isDevelopment } from "@/lib/dev-only";
import { FieldConfigDemo } from "./field-config-demo";

export const metadata = { title: "Field configuration demo · SchoolFlow" };

/** Demo screen for the Configure button (T0.8b, D-076); development only. */
export default function FieldConfigDemoPage() {
  if (!isDevelopment()) notFound();
  return <FieldConfigDemo />;
}
