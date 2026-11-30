import { NextRequest } from "next/server";
import { describe, expect, it, vi } from "vitest";
import { canOpenPath } from "@/config/modules";
import {
  enqueue,
  itemSize,
  marksKey,
  requestFor,
  waitingMarksCells,
  type NewSave,
} from "@/modules/attendance/offline/queue";
import type { OfflinePack } from "@/modules/attendance/schemas";
import {
  loadMarksDraft,
  marksDraftKey,
  saveMarksDraft,
  savedInSnapshot,
  sheetFromPack,
  snapshotLabel,
} from "../local";
import {
  cellProblem,
  draftOf,
  editMode,
  marksSaveSchema,
  nextCell,
  sameValue,
  valueOf,
} from "../schemas";

const me = vi.hoisted(() => ({ roles: ["accountant"] as string[] }));
vi.mock("@/modules/auth/server/me", () => ({
  fetchMe: async () => ({
    userId: "u1",
    username: "x",
    fullName: "Fake User",
    email: null,
    mustChangePassword: false,
    roles: me.roles,
    school: { id: "s1", name: "Fake School" },
    settings: {},
  }),
}));
vi.mock("@/lib/supabase/server", () => ({ createServerSupabase: async () => ({}) }));
vi.mock("@/lib/supabase/admin", () => ({
  createAdminSupabase: () => {
    throw new Error("the database must not be called for a refused role");
  },
}));

const S1 = "6f1f6c3e-0000-4000-8000-000000000001";
const ES = "6f1f6c3e-0000-4000-8000-0000000000e5";
const SEC = "6f1f6c3e-0000-4000-8000-00000000000a";

describe("cells: absent is a flag, marks 0..full with 2 decimals", () => {
  it("checks a typed cell", () => {
    expect(cellProblem({ text: "", absent: false }, 75)).toBeNull();
    expect(cellProblem({ text: "0", absent: false }, 75)).toBeNull();
    expect(cellProblem({ text: "97.5", absent: false }, 100)).toBeNull();
    expect(cellProblem({ text: "75.5", absent: false }, 75)).toBe("At most 75.");
    expect(cellProblem({ text: "-1", absent: false }, 75)).toBe("Cannot be below 0.");
    expect(cellProblem({ text: "1.234", absent: false }, 75)).toBe("At most 2 decimals.");
    expect(cellProblem({ text: "abc", absent: false }, 75)).toBe("Enter a number.");
    expect(cellProblem({ text: "", absent: true }, 75)).toBeNull();
  });

  it("absent is not 0", () => {
    expect(valueOf({ text: "", absent: true })).toEqual({ marks: null, absent: true });
    expect(valueOf({ text: "0", absent: false })).toEqual({ marks: 0, absent: false });
    expect(sameValue({ marks: null, absent: true }, { marks: 0, absent: false })).toBe(false);
    expect(sameValue({ marks: 70.5, absent: false }, { marks: 70.5, absent: false })).toBe(true);
    expect(draftOf({ marks: 70.5, absent: false })).toEqual({ text: "70.5", absent: false });
    expect(draftOf(undefined)).toEqual({ text: "", absent: false });
  });

  it("the save body refuses absent with marks and too many decimals", () => {
    const base = { batchId: S1, examSubjectId: ES, sectionId: SEC, reason: null };
    expect(
      marksSaveSchema.safeParse({
        ...base,
        rows: [{ studentId: S1, component: "theory", marks: 5, absent: true }],
      }).success,
    ).toBe(false);
    expect(
      marksSaveSchema.safeParse({
        ...base,
        rows: [{ studentId: S1, component: "theory", marks: 5.555, absent: false }],
      }).success,
    ).toBe(false);
    expect(
      marksSaveSchema.parse({
        ...base,
        rows: [{ studentId: S1, component: "theory", marks: null, absent: true }],
      }).rows[0],
    ).toMatchObject({ absent: true, marks: null, clientMarkedAt: null });
  });
});

describe("rights and keyboard", () => {
  it("edit only when the exam and the sheet are open; Owner corrects locked marks", () => {
    expect(editMode({ exam_status: "open", status: "open", is_owner: false })).toBe("edit");
    expect(editMode({ exam_status: "draft", status: "open", is_owner: true })).toBe("read");
    expect(editMode({ exam_status: "open", status: "submitted", is_owner: false })).toBe("read");
    expect(editMode({ exam_status: "open", status: "submitted", is_owner: true })).toBe("correct");
    expect(editMode({ exam_status: "open", status: "verified", is_owner: true })).toBe("correct");
  });

  it("Enter/Tab go down the column, then to the next column; Shift goes back", () => {
    const size = { rows: 3, cols: 2 };
    expect(nextCell({ row: 0, col: 0 }, size, false)).toEqual({ row: 1, col: 0 });
    expect(nextCell({ row: 2, col: 0 }, size, false)).toEqual({ row: 0, col: 1 });
    expect(nextCell({ row: 2, col: 1 }, size, false)).toBeNull();
    expect(nextCell({ row: 0, col: 1 }, size, true)).toEqual({ row: 2, col: 0 });
    expect(nextCell({ row: 0, col: 0 }, size, true)).toBeNull();
  });
});

describe("offline queue for marks (D-112)", () => {
  const save = (rows: { studentId: string; marks: number | null }[]): NewSave => ({
    batchId: crypto.randomUUID(),
    userId: "u1",
    kind: "marks",
    sectionId: marksKey(ES, SEC),
    label: "Math · Class 8 A",
    date: "2026-11-26",
    rows: [],
    marks: {
      examSubjectId: ES,
      sectionId: SEC,
      reason: null,
      rows: rows.map((row) => ({
        studentId: row.studentId,
        component: "theory",
        marks: row.marks,
        absent: false,
        clientMarkedAt: "2026-11-26T10:00:00.000Z",
      })),
    },
  });

  it("a second unsent save of the same sheet merges by student and component", () => {
    let items = enqueue([], save([{ studentId: S1, marks: 10 }]), 1);
    items = enqueue(
      items,
      save([
        { studentId: S1, marks: 12 },
        { studentId: SEC, marks: 5 },
      ]),
      2,
    );
    expect(items).toHaveLength(1);
    expect(itemSize(items[0]!)).toBe(2);
    expect(waitingMarksCells(items, "u1", ES, SEC).find((row) => row.studentId === S1)?.marks).toBe(
      12,
    );
    expect(waitingMarksCells(items, "u2", ES, SEC)).toEqual([]);
  });

  it("sends to the marks endpoint with the batch id", () => {
    const [item] = enqueue([], save([{ studentId: S1, marks: 10 }]), 1);
    const request = requestFor(item!);
    expect(request.url).toBe("/api/v1/marks/sheet");
    expect(request.body).toMatchObject({
      batchId: item!.batchId,
      examSubjectId: ES,
      sectionId: SEC,
    });
  });

  it("attendance items still go to attendance", () => {
    const [item] = enqueue(
      [],
      {
        batchId: "b",
        userId: "u1",
        kind: "students",
        sectionId: SEC,
        label: "A",
        date: "2026-11-26",
        rows: [],
      },
      1,
    );
    expect(requestFor(item!).url).toBe("/api/v1/attendance/students");
  });
});

describe("local drafts and the offline sheet", () => {
  it("drafts are kept per user and sheet and read back safely", () => {
    const store = new Map<string, string>();
    const storage = {
      getItem: (key: string) => store.get(key) ?? null,
      setItem: (key: string, value: string) => void store.set(key, value),
      removeItem: (key: string) => void store.delete(key),
    };
    const key = marksDraftKey("u1", ES, SEC);
    saveMarksDraft(storage, key, { [`${S1}:theory`]: { text: "70", absent: false } });
    expect(loadMarksDraft(storage, key)).toEqual({
      [`${S1}:theory`]: { text: "70", absent: false },
    });
    store.set(key, '{"bad key":{"text":"1","absent":false}}');
    expect(loadMarksDraft(storage, key)).toEqual({});
    saveMarksDraft(storage, key, {});
    expect(store.has(key)).toBe(false);
  });

  it("the pack gives the subject teacher's sheet with students and no stored marks", () => {
    const pack = {
      user_id: "u1",
      today: "2026-11-26",
      generated_at: "",
      types: [],
      sections: [],
      marks: [
        {
          exam_subject_id: ES,
          exam_id: "e",
          exam_name: "First Terminal",
          class_name: "Class 8",
          subject_name: "Math",
          components: [{ component: "theory", full_marks: "75.00" }],
          sections: [
            {
              section_id: SEC,
              section_name: "A",
              status: "open",
              students: [{ id: S1, roll_no: 1, full_name: "Asha Fake" }],
            },
          ],
        },
      ],
    } satisfies OfflinePack;
    const sheet = sheetFromPack(pack, ES, SEC);
    expect(sheet?.components[0]?.full_marks).toBe(75);
    expect(sheet?.rows[0]).toEqual({
      student_id: S1,
      full_name: "Asha Fake",
      roll_no: 1,
      marks: {},
    });
    expect(sheetFromPack(pack, ES, null)).toBeNull();
    expect(sheet?.snapshot_at).toBeNull();
    expect(sheet && savedInSnapshot(sheet, S1, "theory")).toBe(false);
  });

  it("C3: a pack with the snapshot shows saved marks read-only; empty cells stay typeable", () => {
    const S2 = "6f1f6c3e-0000-4000-8000-0000000000b2";
    const S3 = "6f1f6c3e-0000-4000-8000-0000000000b3";
    const pack = {
      user_id: "u1",
      today: "2026-11-27",
      generated_at: "2026-11-27T03:15:00+00:00",
      types: [],
      sections: [],
      marks: [
        {
          exam_subject_id: ES,
          exam_id: "e",
          exam_name: "First Terminal",
          class_name: "Class 8",
          subject_name: "Math",
          components: [
            { component: "theory", full_marks: "75.00" },
            { component: "practical", full_marks: "25.00" },
          ],
          marks_snapshot: true,
          sections: [
            {
              section_id: SEC,
              section_name: "A",
              status: "open",
              students: [
                {
                  id: S1,
                  roll_no: 1,
                  full_name: "Asha Fake",
                  marks: { theory: { marks: "70.50", absent: false } },
                },
                {
                  id: S2,
                  roll_no: 2,
                  full_name: "Bimal Fake",
                  marks: { theory: { marks: null, absent: true } },
                },
                { id: S3, roll_no: 3, full_name: "Chandra Fake" },
              ],
            },
          ],
        },
      ],
    } satisfies OfflinePack;
    const sheet = sheetFromPack(pack, ES, SEC)!;
    expect(sheet.snapshot_at).toBe("2026-11-27T03:15:00+00:00");
    expect(sheet.rows[0]?.marks).toEqual({ theory: { marks: 70.5, absent: false } });
    expect(savedInSnapshot(sheet, S1, "theory")).toBe(true);
    expect(savedInSnapshot(sheet, S2, "theory")).toBe(true);
    expect(savedInSnapshot(sheet, S1, "practical")).toBe(false);
    expect(savedInSnapshot(sheet, S3, "theory")).toBe(false);
    // 03:15 UTC is 09:00 in Kathmandu.
    expect(snapshotLabel(sheet.snapshot_at!)).toMatch(/ 09:00$/);
    expect(snapshotLabel("not a date")).toBe("");
  });
});

describe("API and pages", () => {
  it("Accountant gets 403 on every marks route; Teacher cannot unlock", async () => {
    const sheet = await import("@/app/api/v1/marks/sheet/route");
    const submit = await import("@/app/api/v1/marks/submit/route");
    const unlock = await import("@/app/api/v1/marks/unlock/route");
    const assignments = await import("@/app/api/v1/marks/assignments/route");
    const post = (url: string, body: unknown, method = "POST") =>
      new NextRequest(`http://localhost${url}`, { method, body: JSON.stringify(body) });
    me.roles = ["accountant"];
    const refused = await Promise.all([
      assignments.GET(new NextRequest("http://localhost/api/v1/marks/assignments")),
      sheet.GET(new NextRequest(`http://localhost/api/v1/marks/sheet?examSubjectId=${ES}`)),
      sheet.PUT(
        post(
          "/api/v1/marks/sheet",
          { batchId: S1, examSubjectId: ES, sectionId: null, rows: [] },
          "PUT",
        ),
      ),
      submit.POST(post("/api/v1/marks/submit", { examSubjectId: ES, sectionId: null })),
      unlock.POST(
        post("/api/v1/marks/unlock", { examSubjectId: ES, sectionId: null, reason: "fix it" }),
      ),
    ]);
    expect(refused.map((response) => response.status)).toEqual([403, 403, 403, 403, 403]);
    me.roles = ["teacher"];
    const teacherUnlock = await unlock.POST(
      post("/api/v1/marks/unlock", { examSubjectId: ES, sectionId: null, reason: "fix it" }),
    );
    expect(teacherUnlock.status).toBe(403);
  });

  it("Marks Entry opens for Teacher, Owner and Manager, not the Accountant", () => {
    expect(canOpenPath("/academics/marks", ["teacher"])).toBe(true);
    expect(canOpenPath("/academics/marks", ["manager"])).toBe(true);
    expect(canOpenPath("/academics/marks", ["accountant"])).toBe(false);
  });
});
