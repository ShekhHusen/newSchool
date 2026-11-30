// One-time temporary passwords (FR-9): shown once to the Owner, never stored or logged.
// No look-alike characters (0/O, 1/l/I) so it can be read out or copied by hand.
const ALPHABET = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";

type RandomSource = (bytes: Uint8Array) => Uint8Array;
const cryptoRandom: RandomSource = (bytes) => crypto.getRandomValues(bytes);

/** e.g. "Kp7m-Xw4r-Tz9q": 12 random characters (about 69 bits) in three groups. */
export function generateTemporaryPassword(random: RandomSource = cryptoRandom): string {
  const chars: string[] = [];
  // Rejection sampling keeps every character equally likely.
  const limit = 256 - (256 % ALPHABET.length);
  while (chars.length < 12) {
    for (const byte of random(new Uint8Array(24))) {
      if (byte < limit && chars.length < 12) chars.push(ALPHABET[byte % ALPHABET.length]!);
    }
  }
  return [chars.slice(0, 4), chars.slice(4, 8), chars.slice(8)].map((g) => g.join("")).join("-");
}
