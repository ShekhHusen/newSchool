import { afterEach, describe, expect, it, vi } from "vitest";

// The gallery holds sample data, so production must answer 404 (D-062).
vi.mock("../design-preview", () => ({ DesignPreview: () => null }));

describe("/design-preview", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it("is not found in production", async () => {
    vi.stubEnv("NODE_ENV", "production");
    const { default: DesignPreviewPage } = await import("../page");
    expect(() => DesignPreviewPage()).toThrow(/NEXT_HTTP_ERROR_FALLBACK;404/);
  });
});
