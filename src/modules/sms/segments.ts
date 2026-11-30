/**
 * SMS length (Unicode segments). Text made only of the GSM 7-bit alphabet fits 160
 * characters in one SMS and 153 per part when longer; the extension characters
 * (^ { } \ [ ] ~ | €) count twice. Any other character (Devanagari, emoji, curly
 * quotes) switches the whole message to UCS-2: 70 in one SMS, 67 per part, counted in
 * UTF-16 code units (an emoji is two).
 */
const GSM_BASIC =
  "@£$¥èéùìòÇ\nØø\rÅåΔ_ΦΓΛΩΠΨΣΘΞÆæßÉ !\"#¤%&'()*+,-./0123456789:;<=>?" +
  "¡ABCDEFGHIJKLMNOPQRSTUVWXYZÄÖÑÜ§¿abcdefghijklmnopqrstuvwxyzäöñüà";
const GSM_EXTENDED = "^{}\\[~]|€\f";

const basic = new Set(GSM_BASIC.split(""));
const extended = new Set(GSM_EXTENDED.split(""));

export type SmsLength = {
  encoding: "GSM-7" | "Unicode";
  /** Characters as the network counts them (extension characters count 2). */
  units: number;
  segments: number;
  /** Characters left in the last segment. */
  remaining: number;
  perSegment: number;
};

export const MAX_SEGMENTS = 6;

export function smsLength(text: string): SmsLength {
  let units = 0;
  let gsm = true;
  for (const char of text) {
    if (basic.has(char)) units += 1;
    else if (extended.has(char)) units += 2;
    else {
      gsm = false;
      break;
    }
  }
  if (!gsm) units = text.length; // UTF-16 code units
  const single = gsm ? 160 : 70;
  const multi = gsm ? 153 : 67;
  const segments = units === 0 ? 0 : units <= single ? 1 : Math.ceil(units / multi);
  const perSegment = segments <= 1 ? single : multi;
  const remaining = segments === 0 ? single : segments * perSegment - units;
  return { encoding: gsm ? "GSM-7" : "Unicode", units, segments, remaining, perSegment };
}
