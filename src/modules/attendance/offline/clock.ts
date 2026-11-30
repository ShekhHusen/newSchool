import type { ServerClockSample } from "@/lib/api-fetch";

// D-148: marks saved offline on two devices of one teacher are compared by the device
// clocks, so Pending Sync warns when this device's clock is far from the server's.

/** More than this off the server = a warning on Pending Sync. */
export const CLOCK_LIMIT_MS = 10 * 60_000;
/** A sample whose round trip took longer than this is too rough to judge. */
const MAX_ROUND_TRIP_MS = 30_000;

/**
 * How far this device's clock is ahead of the server (negative = behind), in ms, or null
 * when the sample cannot tell. The Date header has whole seconds: the server's moment is
 * taken as the middle of that second, the device's as the middle of the round trip.
 */
export function clockSkewMs(sample: ServerClockSample): number | null {
  if (!sample.serverDate) return null;
  const server = Date.parse(sample.serverDate);
  const roundTrip = sample.receivedAt - sample.sentAt;
  if (!Number.isFinite(server) || roundTrip < 0 || roundTrip > MAX_ROUND_TRIP_MS) return null;
  const device = sample.sentAt + roundTrip / 2;
  return Math.round(device - (server + 500));
}

/** The Pending Sync warning, or null when the clock is close enough (or unknown). */
export function clockWarning(skewMs: number | null): string | null {
  if (skewMs === null || Math.abs(skewMs) <= CLOCK_LIMIT_MS) return null;
  const minutes = Math.round(Math.abs(skewMs) / 60_000);
  const way = skewMs > 0 ? "ahead of" : "behind";
  return (
    `This device's clock is about ${minutes} minutes ${way} the server. ` +
    "Set the right date and time on this device: marks saved offline on two devices are compared by their clocks."
  );
}
