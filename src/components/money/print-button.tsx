"use client";

import { Printer } from "lucide-react";
import { Button } from "@/components/ui/button";

/** Opens the browser's print dialog; hidden on paper. */
export function PrintButton() {
  return (
    <div className="mb-3 flex justify-end print:hidden">
      <Button onClick={() => window.print()}>
        <Printer className="size-4" aria-hidden />
        Print
      </Button>
    </div>
  );
}
