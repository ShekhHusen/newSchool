/** Pages under /dev and endpoints under /api/dev exist only in development (D-062, D-066). */
export function isDevelopment(): boolean {
  return process.env.NODE_ENV !== "production";
}
