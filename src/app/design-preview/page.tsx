import { notFound } from "next/navigation";
import { DesignPreview } from "./design-preview";

export const metadata = { title: "Design preview · SchoolFlow" };

/** Component gallery with sample data; development only (D-062). */
export default function DesignPreviewPage() {
  if (process.env.NODE_ENV === "production") notFound();
  return <DesignPreview />;
}
