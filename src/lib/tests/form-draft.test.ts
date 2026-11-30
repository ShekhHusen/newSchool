import { describe, expect, it } from "vitest";
import { clearDraft, draftKey, loadDraft, saveDraft } from "@/lib/form-draft";

function memoryStorage() {
  const map = new Map<string, string>();
  return {
    map,
    getItem: (key: string) => map.get(key) ?? null,
    setItem: (key: string, value: string) => void map.set(key, value),
    removeItem: (key: string) => void map.delete(key),
  };
}

const FIELDS = ["payer", "amount", "password"];

describe("form drafts (D-069)", () => {
  it("saves typed values and restores them", () => {
    const storage = memoryStorage();
    saveDraft(storage, "receipt", { payer: "Demo Payer", amount: "1250.50", password: "" });
    expect(loadDraft(storage, "receipt", FIELDS)).toEqual({
      payer: "Demo Payer",
      amount: "1250.50",
    });
  });

  it("never writes excluded fields such as passwords", () => {
    const storage = memoryStorage();
    saveDraft(storage, "login", { payer: "x", password: "secret-value" }, ["password"]);
    expect(storage.map.get(draftKey("login"))).not.toContain("secret-value");
    expect(loadDraft(storage, "login", FIELDS)).toEqual({ payer: "x" });
  });

  it("removes the draft when every field is empty, and on clear", () => {
    const storage = memoryStorage();
    saveDraft(storage, "receipt", { payer: "a" });
    saveDraft(storage, "receipt", { payer: "" });
    expect(storage.map.size).toBe(0);
    saveDraft(storage, "receipt", { payer: "a" });
    clearDraft(storage, "receipt");
    expect(loadDraft(storage, "receipt", FIELDS)).toBeNull();
  });

  it("ignores broken or foreign data", () => {
    const storage = memoryStorage();
    storage.setItem(draftKey("receipt"), "{not json");
    expect(loadDraft(storage, "receipt", FIELDS)).toBeNull();
    storage.setItem(draftKey("receipt"), JSON.stringify({ payer: 5, other: "x" }));
    expect(loadDraft(storage, "receipt", FIELDS)).toBeNull();
  });

  it("survives storage that throws (private mode)", () => {
    const broken = {
      getItem: () => {
        throw new Error("blocked");
      },
      setItem: () => {
        throw new Error("blocked");
      },
      removeItem: () => {
        throw new Error("blocked");
      },
    };
    expect(() => saveDraft(broken, "f", { payer: "a" })).not.toThrow();
    expect(loadDraft(broken, "f", FIELDS)).toBeNull();
    expect(() => clearDraft(broken, "f")).not.toThrow();
  });
});
