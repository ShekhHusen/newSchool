// Where a user is locked out (D-153). The database sends only the start of each IP
// ("203.0.113.x"), "this school's network" for a known place, or "every place" for an
// account-wide (two-factor) lock; never the full IP.

export type LockPlace = { place: string; lockedUntil: string };

/** "Locked from 1 place" / "Locked from N places". */
export function lockedFromText(places: LockPlace[]): string {
  const n = places.length;
  return `Locked from ${n} ${n === 1 ? "place" : "places"}`;
}

/** Distinct place names in the order sent (latest lock first), joined for one line. */
export function lockPlacesText(places: LockPlace[]): string {
  return [...new Set(places.map((item) => item.place))].join(", ");
}
