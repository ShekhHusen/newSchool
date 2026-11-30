import { z } from "zod";

type Context = { params: Promise<{ id: string }> };

/** The `:id` of a route as a uuid, or null (then the route answers 404). */
export async function idOf(context: Context): Promise<string | null> {
  const parsed = z.uuid().safeParse((await context.params).id);
  return parsed.success ? parsed.data : null;
}

export type { Context };
