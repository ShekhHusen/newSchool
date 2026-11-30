import { createHash, createHmac, hkdfSync, randomBytes, randomInt } from "node:crypto";
import { encryptionKey } from "@/modules/sms/server/secret-box";

/*
 * Portal secrets (D-130). The 6-digit code is stored only as an HMAC with a key derived
 * from the server's SMS_ENCRYPTION_KEY, so a copy of the database alone cannot test the
 * million possible codes. The session token is 32 random bytes; only its SHA-256 is stored.
 */
function otpKey(): Buffer {
  return Buffer.from(
    hkdfSync("sha256", encryptionKey(), Buffer.alloc(0), "schoolflow-portal-otp", 32),
  );
}

export const newOtp = () => String(randomInt(0, 1_000_000)).padStart(6, "0");

export function otpHash(school: string, phone: string, code: string): string {
  return createHmac("sha256", otpKey()).update(`${school}:${phone}:${code}`).digest("hex");
}

export const newSessionToken = () => randomBytes(32).toString("base64url");

export const tokenHash = (token: string) => createHash("sha256").update(token).digest("hex");

export const otpSmsText = (code: string) =>
  `SchoolFlow portal code: ${code}. Valid for 5 minutes. Do not share it with anyone.`;
