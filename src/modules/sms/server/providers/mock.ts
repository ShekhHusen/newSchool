import type { SmsProvider } from "./types";

/**
 * Mock provider for tests and demos: sends nothing. Every number is "sent" and, when the
 * worker asks next time, "delivered"; a number ending in 0000 always fails, so the failed
 * path can be shown too.
 */
export function createMockProvider(): SmsProvider {
  return {
    async send({ to, ref }) {
      if (to.endsWith("0000")) {
        return {
          ok: false,
          error: "Mock provider: numbers ending in 0000 always fail.",
          retry: false,
        };
      }
      return { ok: true, providerId: `mock-${ref}` };
    },
    async status(providerId) {
      return providerId.startsWith("mock-") ? "delivered" : null;
    },
    async balance() {
      return { credits: 1000 };
    },
  };
}
