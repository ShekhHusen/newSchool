import { cache } from "react";
import { createServerSupabase } from "@/lib/supabase/server";
import { fetchMe } from "./me";

/**
 * The signed-in user for SERVER COMPONENTS (the signed-in layout and its pages): one
 * `get_me()` per page render, shared by the layout and the page (React `cache`, scoped
 * to this one request; nothing is kept between requests or users). Perf phase 2: before,
 * the layout and the page each called get_me. Route handlers and the middleware keep
 * calling `fetchMe` themselves.
 */
export const currentMe = cache(async () => fetchMe(await createServerSupabase()));
