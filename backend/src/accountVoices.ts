/** The free voice's ElevenLabs voices, in gallery order. Mirrors config/account-voices.json, which
 *  the Mac and Windows apps bundle; `npm run check:voices` fails when the two drift apart. */
export const ACCOUNT_VOICE_IDS: readonly string[] = [
  "EXAVITQu4vr4xnSDxMaL", // Sarah
  "SAz9YHcvj6GT2YYXdXww", // River
  "Xb7hH8MSUJpSbSDYk0k2", // Alice
  "XrExE9yKIg1WjnnlVkGX", // Matilda
  "hpp4J3VqNfWAUOO0d1Us", // Bella
  "cgSgspJ2msm6clMCkdW9", // Jessica
  "pFZP5JQG7iQjIQuC4Bku", // Lily
  "JBFqnCBsd6RMkjVDRZzb", // George
  "onwK4e9ZLuTAKqWW03F9", // Daniel
  "nPczCjzI2devNBz1zQrb", // Brian
  "cjVigY5qzO86Huf0OWal", // Eric
  "iP95p4xoKVk53GoZ742B", // Chris
  "bIHbv24MWmeRgasZH58o", // Will
  "CwhRBWXzGAHq8TQ4Fs17", // Roger
  "pqHfZKP75CvOlQylNhV4", // Bill
  "IKne3meq5aSn9XLyUdCD", // Charlie
];

/** Sarah: the voice for anyone who has not picked one, and for released apps that send none. */
export const DEFAULT_ACCOUNT_VOICE_ID = "EXAVITQu4vr4xnSDxMaL";

/** The voice to speak in: the requested one when it is on the list, otherwise the default. */
export function accountVoiceId(requested: unknown): string {
  return typeof requested === "string" && ACCOUNT_VOICE_IDS.includes(requested) ? requested : DEFAULT_ACCOUNT_VOICE_ID;
}
