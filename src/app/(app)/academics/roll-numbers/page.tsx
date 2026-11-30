import { RollNumbersPage } from "./roll-numbers-page";

export const metadata = { title: "Roll Numbers · SchoolFlow" };
export const dynamic = "force-dynamic";

/** Roll numbers per class section and academic year (T3.3): Owner and Manager. */
export default function RollNumbersRoute() {
  return <RollNumbersPage />;
}
