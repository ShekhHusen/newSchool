import { NextRequest } from "next/server";
import { beforeEach, describe, expect, it, vi } from "vitest";
import { listQuerySchema, pagePath, reportSchema, updateSchema } from "../schemas";

/*
 * T7.7 (D-145): "Report a problem" (anyone signed in; the page path only), the Owner's
 * update (fixed / closed need a note) and the list. Who sees what: support_requests.sql.
 */
const state = vi.hoisted(() => ({ roles: ["teacher"] as string[], calls: [] as { fn: string; args: Record<string, unknown> }[] }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "6f1f6c3e-0000-4000-8000-0000000000e8",
    username: "teacher",
    fullName: "Fake Teacher",
    email: null,
    mustChangePassword: false,
    roles: state.roles,
    school: { id: "6f1f6c3e-0000-4000-8000-0000000000e7", name: "Fake School" },
    settings: {},
  }),
}));
async function fakeRpc(fn: string, args: Record<string, unknown>) {
  state.calls.push({ fn, args });
  return { data: { id: "x", requestNo: 4 }, error: null };
}
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({ rpc: fakeRpc }) }));
vi.mock("@/lib/supabase/admin", () => ({ createAdminSupabase: () => ({ rpc: fakeRpc }) }));
beforeEach(() => {
  state.roles = ["teacher"];
  state.calls = [];
});
const req = (method: string, url: string, body?: unknown) =>
  new NextRequest(`http://localhost${url}`, {
    method,
    ...(body === undefined ? {} : { body: JSON.stringify(body), headers: { "content-type": "application/json" } }),
  });
const ID = "6f1f6c3e-0000-4000-8000-0000000000e1";

describe("support request input", () => {
  it("a summary of 5+ characters; normal by default; the page is a path of this site", () => {
    expect(reportSchema.parse({ summary: "Receipt does not print" }).urgency).toBe("normal");
    expect(reportSchema.safeParse({ summary: "bad" }).success).toBe(false);
    expect(reportSchema.safeParse({ summary: "Receipt does not print", page: "https://evil.example/x" }).success).toBe(false);
    expect(reportSchema.safeParse({ summary: "Receipt does not print", page: "/money-in/fees/receipt/[id]" }).success).toBe(true);
  });
  it("the page sent is the path only (a query can hold names)", () => {
    expect(pagePath("/people/students?q=Sita#top")).toBe("/people/students");
  });
  it("fixed or closed need what was done; the list filter", () => {
    expect(updateSchema.safeParse({ status: "fixed" }).success).toBe(false);
    expect(updateSchema.safeParse({ status: "fixed", resolution: "Pop-ups allowed" }).success).toBe(true);
    expect(updateSchema.safeParse({ status: "in_progress" }).success).toBe(true);
    expect(listQuerySchema.parse({})).toEqual({ status: "active", page: 1, pageSize: 25 });
  });
});

describe("support API", () => {
  it("a Teacher reports (actor from the session, 201 with the number)", async () => {
    const route = await import("@/app/api/v1/support-requests/route");
    const response = await route.POST(req("POST", "/api/v1/support-requests", { summary: "Section list is empty", urgency: "blocking", page: "/attendance" }));
    expect(response.status).toBe(201);
    expect((await response.json()).data.requestNo).toBe(4);
    expect(state.calls[0]).toMatchObject({
      fn: "support_request_create",
      args: { p_actor: "6f1f6c3e-0000-4000-8000-0000000000e8", p_page: "/attendance", p_urgency: "blocking" },
    });
  });
  it("the list goes to the database with paging; 'all' is no filter", async () => {
    const route = await import("@/app/api/v1/support-requests/route");
    expect((await route.GET(req("GET", "/api/v1/support-requests?status=all&page=3&pageSize=25"))).status).toBe(200);
    expect(state.calls.at(-1)).toMatchObject({ fn: "support_request_list", args: { p_status: null, p_limit: 25, p_offset: 50 } });
  });
  it("only the Owner updates; a bad id is 404", async () => {
    const route = await import("@/app/api/v1/support-requests/[id]/route");
    const patch = (id: string, body: unknown) => route.PATCH(req("PATCH", `/api/v1/support-requests/${id}`, body), { params: Promise.resolve({ id }) });
    for (const role of ["teacher", "manager", "accountant"]) {
      state.roles = [role];
      expect((await patch(ID, { status: "in_progress" })).status).toBe(403);
    }
    state.roles = ["owner"];
    expect((await patch("nope", { status: "in_progress" })).status).toBe(404);
    expect((await patch(ID, { status: "closed" })).status).toBe(422);
    expect((await patch(ID, { status: "fixed", resolution: "Pop-ups allowed" })).status).toBe(200);
    expect(state.calls).toEqual([
      { fn: "support_request_update", args: expect.objectContaining({ p_id: ID, p_status: "fixed", p_resolution: "Pop-ups allowed" }) },
    ]);
  });
});
