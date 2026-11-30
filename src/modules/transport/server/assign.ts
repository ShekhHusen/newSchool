import type { Actor } from "@/modules/auth/server/require-role";
import type { AssignInput } from "../schemas";
import { write } from "./db";

export type AssignResult = {
  id: string;
  fee_paisa: number;
  unchanged: boolean;
  route_students: number;
  capacity: number | null;
  over_capacity: boolean;
  /** T4.5: the new stop starts on the first unbilled month instead of the one asked. */
  start_moved?: boolean;
  start_bs_year?: number;
  start_bs_month?: number;
};

/** Assign or change a student's stop (transport_assign: fee plan line from the start month). */
export function assignTransport(actor: Actor, studentId: string, input: AssignInput) {
  return write<AssignResult>("transport_assign", {
    p_actor: actor.userId,
    p_student: studentId,
    p_stop: input.stopId,
    p_start_bs_year: input.startBsYear,
    p_start_bs_month: input.startBsMonth,
    p_ip: actor.ip,
  });
}

/** End a student's transport after a BS month. */
export function endTransport(
  actor: Actor,
  studentId: string,
  endBsYear: number,
  endBsMonth: number,
) {
  return write<void>("transport_end", {
    p_actor: actor.userId,
    p_student: studentId,
    p_end_bs_year: endBsYear,
    p_end_bs_month: endBsMonth,
    p_ip: actor.ip,
  });
}
