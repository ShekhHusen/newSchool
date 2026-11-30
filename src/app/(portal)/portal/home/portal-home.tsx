"use client";

import { useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/button";
import { Select } from "@/components/ui/select";
import { ApiError, apiFetch } from "@/lib/api-fetch";
import { cn } from "@/lib/cn";
import type { PortalMe } from "@/modules/portal/schemas";
import { AttendancePart, DuesPart, EventsPart, ResultsPart } from "./portal-parts";

type Tab = "attendance" | "dues" | "results" | "events";
const LABELS: Record<Tab, string> = {
  attendance: "Attendance",
  dues: "Dues and receipts",
  results: "Results",
  events: "Events",
};

/** The signed-in number's children only; parts the school switched off are not shown. */
export function PortalHome() {
  const router = useRouter();
  const [me, setMe] = useState<PortalMe | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [child, setChild] = useState("");
  const [tab, setTab] = useState<Tab | null>(null);

  useEffect(() => {
    apiFetch<{ data: PortalMe }>("/api/v1/portal/me")
      .then((body) => {
        setMe(body.data);
        setChild(body.data.children[0]?.student_id ?? "");
      })
      .catch((cause) => {
        if (cause instanceof ApiError && cause.code === "UNAUTHENTICATED")
          router.replace("/portal/ended");
        else setError("Could not load the portal. Try again.");
      });
  }, [router]);

  async function signOut() {
    await apiFetch("/api/v1/portal/logout", { method: "POST", json: {} }).catch(() => undefined);
    router.replace("/portal/ended");
  }

  if (!me) return <p className="text-sm text-ink-muted">{error ?? "Loading…"}</p>;
  const tabs = (["attendance", "dues", "results", "events"] as Tab[]).filter(
    (key) => key === "events" || me.show[key],
  );
  const active = tab && tabs.includes(tab) ? tab : (tabs[0] ?? "events");

  return (
    <div className="flex flex-col gap-3">
      <header className="flex flex-wrap items-center justify-between gap-2">
        <div>
          <h1 className="text-xl font-semibold">{me.school_name}</h1>
          <p className="text-sm text-ink-muted">Parent Portal · {me.phone_hint}</p>
        </div>
        <Button variant="secondary" size="sm" onClick={signOut}>
          Sign out
        </Button>
      </header>
      {me.children.length > 1 && (
        <Select
          label="Child"
          value={child}
          onChange={(event) => setChild(event.target.value)}
          options={me.children.map((item) => ({
            value: item.student_id,
            label: `${item.full_name} (${item.class_name}${item.section_name ? ` ${item.section_name}` : ""})`,
          }))}
        />
      )}
      {me.children.length === 1 && (
        <p className="text-sm">
          {me.children[0]?.full_name} · {me.children[0]?.class_name}
          {me.children[0]?.section_name ? ` ${me.children[0].section_name}` : ""}
        </p>
      )}
      <nav aria-label="Portal" className="flex flex-wrap gap-1">
        {tabs.map((key) => (
          <button
            key={key}
            type="button"
            aria-current={key === active ? "page" : undefined}
            onClick={() => setTab(key)}
            className={cn(
              "rounded border px-2 py-1 text-sm",
              key === active
                ? "border-primary bg-primary-soft text-primary"
                : "border-line bg-surface text-ink hover:bg-bg",
            )}
          >
            {LABELS[key]}
          </button>
        ))}
      </nav>
      {active === "attendance" && child && <AttendancePart studentId={child} />}
      {active === "dues" && <DuesPart studentId={child} family={me.children.length > 1} />}
      {active === "results" && child && <ResultsPart studentId={child} />}
      {active === "events" && <EventsPart />}
    </div>
  );
}
