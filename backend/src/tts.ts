import type { Context } from "hono";
import { getEnv, type Env } from "./env.js";
import type { AccountContext } from "./account.js";
import type { SpendLedger } from "./ledger.js";
import { accountVoiceId } from "./accountVoices.js";

/** The most one /tts call may speak. The app splits answers into pieces well under this (about 350). */
export const SPOKEN_CHARS = 400;
/** How many characters the free voice may speak on ElevenLabs in one UTC day, all accounts together.
 *  It replaced asking ElevenLabs for the plan's remainder before speaking: that lookup took about
 *  1.2 s from the VPS and pushed first pieces past the app's deadline. The grant is far larger than
 *  real use, so the default is deliberately generous; ELEVENLABS_DAILY_CHARS overrides it. */
const DEFAULT_DAILY_CHARS = 1_000_000;
let today: { day: number; spoken: number } = { day: -1, spoken: 0 };
export function resetDailyVoiceCount() { today = { day: -1, spoken: 0 }; }
const utcDay = (now: number) => Math.floor(now / 86_400_000);
const dailyCap = (env: Env) => {
  const n = Number(env.ELEVENLABS_DAILY_CHARS || NaN);
  return Number.isFinite(n) && n >= 0 ? n : DEFAULT_DAILY_CHARS;
};

/** What ElevenLabs may still speak today. Counted in memory: a restart starts the day again, which
 *  costs at most one more day's limit. */
export function elevenLabsDailyRemaining(env: Env, now = Date.now()): number {
  const spoken = today.day === utcDay(now) ? today.spoken : 0;
  return Math.max(0, dailyCap(env) - spoken);
}
function spendToday(characters: number, now = Date.now()) {
  const day = utcDay(now);
  today = { day, spoken: (today.day === day ? today.spoken : 0) + characters };
}

const base = (env: Env) => (env.ELEVENLABS_BASE_URL || "https://api.elevenlabs.io").replace(/\/$/, "");

/** What the reservation is told is left when OpenAI speaks: no shared plan to run out of, only the
 *  per-account limits (and the guest limit) the ledger enforces. Fits Postgres' integer. */
const OPENAI_SPEECH_GLOBAL_CHARS = 1_000_000_000;

/** The free voice. ElevenLabs while today's shared limit has room, then OpenAI speech on the backend's key
 *  (the free ElevenLabs plan is 10,000 characters a month for everyone together, and the first real
 *  user ran past it in an evening); OpenAI also takes over when an ElevenLabs request fails. Each
 *  account's own character limits apply whichever voice speaks. */
export async function speakOnGrant(c: Context, ledger: SpendLedger): Promise<Response> {
  const env = getEnv(c);
  const canUseOpenAI = Boolean(env.OPENAI_API_KEY);
  if (!env.ELEVENLABS_API_KEY && !canUseOpenAI) return c.json({ error: "tts_budget" }, 402);
  let req: { text?: string; voice_id?: unknown; language?: unknown; stream?: unknown } = {};
  try { req = JSON.parse((await c.req.text()) || "{}"); } catch { return c.json({ error: "body must be JSON" }, 400); }
  const text = typeof req.text === "string" ? req.text.trim() : "";
  if (!text) return c.json({ error: "body must be JSON with `text`" }, 400);
  // Trimming here used to answer 200 with only the start of the piece spoken and the rest lost
  // without a word (deep test F-40). Refusing lets the app speak the whole piece with the Mac voice.
  if (text.length > SPOKEN_CHARS) {
    console.error(`tts: refused a ${text.length}-character piece (limit ${SPOKEN_CHARS})`);
    return c.json({ error: "text_too_long" }, 413);
  }
  const account = c.get("account" as never) as AccountContext;
  // Apps since 0.16 ask for raw PCM they can play as it arrives; released apps get a whole MP3.
  const stream = req.stream === true;
  const elevenLabsRemaining = env.ELEVENLABS_API_KEY ? elevenLabsDailyRemaining(env) : 0;
  const useElevenLabs = elevenLabsRemaining >= text.length;
  if (!useElevenLabs && !canUseOpenAI) return c.json({ error: "tts_budget" }, 402); // the app falls back to the Mac's voice, silently
  let reserved: Awaited<ReturnType<SpendLedger["reserveCharacters"]>>;
  try {
    reserved = await ledger.reserveCharacters(account.userId, text.length, account.limits,
      useElevenLabs ? elevenLabsRemaining : OPENAI_SPEECH_GLOBAL_CHARS);
  } catch {
    console.error("tts: character reservation failed");
    return c.json({ error: "tts_budget" }, 402);
  }
  if (!reserved.ok) return c.json({ error: "tts_budget" }, 402);
  if (useElevenLabs) {
    spendToday(text.length);
    const spoken = await speakWithElevenLabs(env, text, accountVoiceId(req.voice_id), accountSpeechModel(req.language), stream);
    if (spoken) return spoken;
    if (!canUseOpenAI) return c.json({ error: "tts_budget" }, 402);
  }
  return (await speakWithOpenAI(env, text, stream)) ?? c.json({ error: "tts_budget" }, 402);
}

/** Reply languages ElevenLabs' multilingual model does not speak; Flash reads them, as it always has.
 *  Urdu is offered on Windows. */
const FLASH_ONLY_LANGUAGES = new Set(["te", "bn", "mr", "kn", "ml", "ur"]);

/** The model for the free voice: the more natural multilingual one (about 0.2 s slower to a whole
 *  piece, twice the credits; the grant covers it), Flash where only Flash will do. A missing or
 *  unknown language (released apps send none) gets the multilingual model. */
export function accountSpeechModel(language: unknown): "eleven_multilingual_v2" | "eleven_flash_v2_5" {
  return typeof language === "string" && FLASH_ONLY_LANGUAGES.has(language) ? "eleven_flash_v2_5" : "eleven_multilingual_v2";
}

/** What a stream request answers with: signed 16-bit little-endian mono at 24 kHz, from either vendor. */
const STREAMED_AUDIO_TYPE = "audio/pcm;rate=24000";

async function speakWithElevenLabs(env: Env, text: string, voiceId: string, modelId: string, stream: boolean): Promise<Response | undefined> {
  let upstream: Response;
  const url = stream
    ? `${base(env)}/v1/text-to-speech/${voiceId}/stream?output_format=pcm_24000`
    : `${base(env)}/v1/text-to-speech/${voiceId}`;
  try {
    upstream = await fetch(url, {
      method: "POST",
      headers: { "xi-api-key": env.ELEVENLABS_API_KEY ?? "", "content-type": "application/json", accept: stream ? "audio/pcm" : "audio/mpeg" },
      body: JSON.stringify({ text, model_id: modelId, voice_settings: { stability: 0.5, similarity_boost: 0.75 } }),
    });
  } catch {
    console.error("tts: ElevenLabs request failed");
    return undefined;
  }
  if (!upstream.ok || !upstream.body) {
    console.error(`tts: ElevenLabs ${upstream.status}`);
    return undefined;
  }
  return new Response(upstream.body, { headers: { "content-type": stream ? STREAMED_AUDIO_TYPE : "audio/mpeg" } });
}

async function speakWithOpenAI(env: Env, text: string, stream = false): Promise<Response | undefined> {
  const openaiBase = (env.OPENAI_BASE_URL || "https://api.openai.com/v1").replace(/\/$/, "");
  let upstream: Response;
  try {
    upstream = await fetch(`${openaiBase}/audio/speech`, {
      method: "POST",
      headers: { authorization: `Bearer ${env.OPENAI_API_KEY ?? ""}`, "content-type": "application/json" },
      body: JSON.stringify({ model: env.OPENAI_TTS_MODEL || "gpt-4o-mini-tts", voice: env.OPENAI_TTS_VOICE || "marin", input: text, response_format: stream ? "pcm" : "mp3" }),
    });
  } catch {
    console.error("tts: OpenAI speech request failed");
    return undefined;
  }
  if (!upstream.ok || !upstream.body) {
    console.error(`tts: OpenAI speech ${upstream.status}`);
    return undefined;
  }
  return new Response(upstream.body, { headers: { "content-type": stream ? STREAMED_AUDIO_TYPE : "audio/mpeg" } });
}
