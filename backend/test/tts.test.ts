import { describe, it, expect, vi, afterEach, beforeEach } from "vitest";
import { Hono } from "hono";
import { speakOnGrant, elevenLabsDailyRemaining, resetDailyVoiceCount, accountSpeechModel } from "../src/tts.js";
import { requireAccount } from "../src/account.js";
import { MemorySpendLedger } from "../src/ledger.js";

beforeEach(() => resetDailyVoiceCount());
afterEach(() => vi.unstubAllGlobals());

function stub() {
  const f = vi.fn(async (_url: string) => new Response(new Uint8Array([1, 2, 3]), { headers: { "content-type": "audio/mpeg" } }));
  vi.stubGlobal("fetch", f);
  return f;
}

function app(ledger: MemorySpendLedger) {
  const a = new Hono();
  a.use("*", async (c, next) => { c.set("principal" as never, { sub: "u1", via: "supabase" } as never); await next(); });
  a.use("*", requireAccount(() => ledger));
  a.post("/tts", (c) => speakOnGrant(c, ledger));
  return a;
}
const env = { ELEVENLABS_API_KEY: "xi" };
const say = (a: Hono, text = "Click Battery.") => a.request("/tts", { method: "POST", body: JSON.stringify({ text }) }, env);

describe("the free voice's daily limit", () => {
  it("never asks ElevenLabs for the plan before speaking: that lookup made first pieces late", async () => {
    const f = stub();
    expect((await say(app(new MemorySpendLedger()))).status).toBe(200);
    expect(f.mock.calls.some(([url]) => String(url).includes("/v1/user/subscription"))).toBe(false);
    expect(f).toHaveBeenCalledTimes(1);
  });

  it("is a million characters a day unless ELEVENLABS_DAILY_CHARS says otherwise", () => {
    expect(elevenLabsDailyRemaining({}, Date.UTC(2026, 11, 3))).toBe(1_000_000);
    expect(elevenLabsDailyRemaining({ ELEVENLABS_DAILY_CHARS: "5000" }, Date.UTC(2026, 11, 3))).toBe(5_000);
  });

  it("counts what was spoken today and starts again at midnight UTC", async () => {
    stub();
    const capped = { ...env, ELEVENLABS_DAILY_CHARS: "1000" };
    const res = await app(new MemorySpendLedger()).request("/tts", { method: "POST", body: JSON.stringify({ text: "a".repeat(300) }) }, capped);
    expect(res.status).toBe(200);
    const today = Date.now();
    expect(elevenLabsDailyRemaining(capped, today)).toBe(700);
    const tomorrow = new Date(today); tomorrow.setUTCHours(24, 0, 0, 1);
    expect(elevenLabsDailyRemaining(capped, tomorrow.getTime())).toBe(1000);
  });
});

describe("speakOnGrant", () => {
  it("speaks with ElevenLabs and counts characters", async () => {
    stub();
    const ledger = new MemorySpendLedger();
    const res = await say(app(ledger));
    expect(res.headers.get("content-type")).toBe("audio/mpeg");
    const s = await ledger.summary("u1", { monthlyMicro: 10e6, dailyMicro: 2e6, globalMonthlyMicro: 1e9, ttsCharsMonthly: 20000, guestTotalMicro: 1_000_000, guestDays: 14, guestTtsChars: 2_000 });
    expect(s.ttsCharsMonth).toBe("Click Battery.".length);
  });

  it("answers tts_budget when the day's ElevenLabs allowance is used up", async () => {
    stub();
    const res = await app(new MemorySpendLedger()).request("/tts", { method: "POST", body: JSON.stringify({ text: "A long answer." }) }, { ...env, ELEVENLABS_DAILY_CHARS: "10" });
    expect(res.status).toBe(402);
    expect(await res.json()).toEqual({ error: "tts_budget" });
  });

  it("answers 413 text_too_long for 600 characters of Hindi, never 200 with partial audio, and spends nothing", async () => {
    const f = stub();
    const ledger = new MemorySpendLedger();
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    const hindi = "नमस्ते दुनिया ".repeat(43).slice(0, 600);
    const res = await say(app(ledger), hindi);
    expect(res.status).toBe(413);
    expect(await res.json()).toEqual({ error: "text_too_long" });
    expect(f.mock.calls.some(([url]) => String(url).includes("text-to-speech"))).toBe(false);
    const s = await ledger.summary("u1", { monthlyMicro: 10e6, dailyMicro: 2e6, globalMonthlyMicro: 1e9, ttsCharsMonthly: 20000, guestTotalMicro: 1_000_000, guestDays: 14, guestTtsChars: 2_000 });
    expect(s.ttsCharsMonth).toBe(0);
    expect(JSON.stringify(log.mock.calls)).toContain("600");
    log.mockRestore();
  });

  it("speaks a piece of exactly 400 characters whole", async () => {
    const f = stub();
    const res = await say(app(new MemorySpendLedger()), "a".repeat(400));
    expect(res.status).toBe(200);
    const ttsCall = f.mock.calls.find(([url]) => String(url).includes("text-to-speech"))!;
    expect(JSON.parse((ttsCall as unknown as [string, RequestInit])[1].body as string).text.length).toBe(400);
  });

  it("answers tts_budget without upstream text or the key when text-to-speech throws", async () => {
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    vi.stubGlobal("fetch", vi.fn(async (_url: string) => {
      throw new Error("upstream said xi leaked");
    }));
    const res = await say(app(new MemorySpendLedger()));
    const body = await res.text();
    expect(res.status).toBe(402);
    expect(JSON.parse(body)).toEqual({ error: "tts_budget" });
    expect(body).not.toContain("leaked");
    expect(JSON.stringify(log.mock.calls)).not.toContain("xi leaked");
    log.mockRestore();
  });

  it("answers tts_budget, not 500, when the ledger reservation rejects", async () => {
    stub();
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    const ledger = new MemorySpendLedger();
    vi.spyOn(ledger, "reserveCharacters").mockRejectedValue(new Error("rpc down xi"));
    const res = await say(app(ledger));
    expect(res.status).toBe(402);
    expect(await res.json()).toEqual({ error: "tts_budget" });
    expect(JSON.stringify(log.mock.calls)).not.toContain("rpc down");
    log.mockRestore();
  });

  it("holds all accounts together to the daily limit", async () => {
    stub();
    const a = app(new MemorySpendLedger());
    const text = "a".repeat(300);
    const capped = { ...env, ELEVENLABS_DAILY_CHARS: "750" };
    const sayCapped = () => a.request("/tts", { method: "POST", body: JSON.stringify({ text }) }, capped);
    expect((await sayCapped()).status).toBe(200);
    expect((await sayCapped()).status).toBe(200);
    const third = await sayCapped();
    expect(third.status).toBe(402);
    expect(await third.json()).toEqual({ error: "tts_budget" });
  });

  it("speaks with OpenAI once the day's ElevenLabs allowance is used up, and still counts the characters", async () => {
    const f = vi.fn(async (_url: string) => new Response(new Uint8Array([4, 5, 6]), { headers: { "content-type": "audio/mpeg" } }));
    vi.stubGlobal("fetch", f);
    const ledger = new MemorySpendLedger();
    const res = await app(ledger).request("/tts", { method: "POST", body: JSON.stringify({ text: "A long answer." }) },
      { ...env, ELEVENLABS_DAILY_CHARS: "10", OPENAI_API_KEY: "sk-test", OPENAI_TTS_MODEL: "gpt-4o-mini-tts", OPENAI_TTS_VOICE: "marin" });
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("audio/mpeg");
    const speech = f.mock.calls.find(([url]) => String(url).endsWith("/audio/speech"))!;
    expect(String(speech[0])).toBe("https://api.openai.com/v1/audio/speech");
    expect(JSON.parse((speech as unknown as [string, RequestInit])[1].body as string)).toMatchObject({ model: "gpt-4o-mini-tts", voice: "marin", input: "A long answer." });
    expect(f.mock.calls.some(([url]) => String(url).includes("text-to-speech"))).toBe(false);
    const s = await ledger.summary("u1", { monthlyMicro: 10e6, dailyMicro: 2e6, globalMonthlyMicro: 1e9, ttsCharsMonthly: 20000, guestTotalMicro: 1_000_000, guestDays: 14, guestTtsChars: 10_000 });
    expect(s.ttsCharsMonth).toBe("A long answer.".length);
  });

  it("speaks with OpenAI when an ElevenLabs request fails", async () => {
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    const f = vi.fn(async (url: string) => {
      if (url.includes("text-to-speech")) return new Response("busy", { status: 503 });
      return new Response(new Uint8Array([7]), { headers: { "content-type": "audio/mpeg" } });
    });
    vi.stubGlobal("fetch", f);
    const res = await app(new MemorySpendLedger()).request("/tts", { method: "POST", body: JSON.stringify({ text: "Hello." }) }, { ...env, OPENAI_API_KEY: "sk-test" });
    expect(res.status).toBe(200);
    expect(f.mock.calls.some(([url]) => String(url).endsWith("/audio/speech"))).toBe(true);
    log.mockRestore();
  });

  it("speaks with OpenAI alone when there is no ElevenLabs key", async () => {
    const f = vi.fn(async () => new Response(new Uint8Array([8]), { headers: { "content-type": "audio/mpeg" } }));
    vi.stubGlobal("fetch", f);
    const res = await app(new MemorySpendLedger()).request("/tts", { method: "POST", body: JSON.stringify({ text: "Hi." }) }, { OPENAI_API_KEY: "sk-test" });
    expect(res.status).toBe(200);
    expect(f).toHaveBeenCalledTimes(1);
  });

  it("still holds each account to its own character limit when OpenAI speaks", async () => {
    vi.stubGlobal("fetch", vi.fn(async () => new Response(new Uint8Array([9]), { headers: { "content-type": "audio/mpeg" } })));
    const ledger = new MemorySpendLedger();
    const a = new Hono();
    a.use("*", async (c, next) => { c.set("principal" as never, { sub: "u1", via: "supabase" } as never); await next(); });
    a.use("*", requireAccount(() => ledger));
    a.use("*", async (c, next) => {
      const account = c.get("account" as never) as { limits: { ttsCharsMonthly: number } };
      account.limits = { ...account.limits, ttsCharsMonthly: 10 };
      await next();
    });
    a.post("/tts", (c) => speakOnGrant(c, ledger));
    const res = await a.request("/tts", { method: "POST", body: JSON.stringify({ text: "More than ten characters." }) }, { ...env, ELEVENLABS_DAILY_CHARS: "0", OPENAI_API_KEY: "sk-test" });
    expect(res.status).toBe(402);
  });
});

describe("the free voice's chosen voice and model", () => {
  const ask = (body: object, extraEnv: Record<string, string> = {}) =>
    app(new MemorySpendLedger()).request("/tts", { method: "POST", body: JSON.stringify(body) }, { ...env, ...extraEnv });
  const speechCall = (f: ReturnType<typeof stub>) => {
    const call = f.mock.calls.find(([url]) => String(url).includes("/v1/text-to-speech/"))!;
    return { url: String(call[0]), body: JSON.parse(String((call as unknown as [string, RequestInit])[1].body)) };
  };

  it("speaks in the picked voice on the multilingual model", async () => {
    const f = stub();
    await ask({ text: "hi", voice_id: "JBFqnCBsd6RMkjVDRZzb", language: "en" });
    const { url, body } = speechCall(f);
    expect(url.endsWith("/v1/text-to-speech/JBFqnCBsd6RMkjVDRZzb")).toBe(true);
    expect(body.model_id).toBe("eleven_multilingual_v2");
  });

  it("speaks Sarah on the multilingual model for a released app that sends only text", async () => {
    const f = stub();
    await ask({ text: "hi" });
    const { url, body } = speechCall(f);
    expect(url.endsWith("/v1/text-to-speech/EXAVITQu4vr4xnSDxMaL")).toBe(true);
    expect(body.model_id).toBe("eleven_multilingual_v2");
  });

  it("refuses a voice off the list and uses Flash for Malayalam", async () => {
    const f = stub();
    await ask({ text: "hi", voice_id: "not-on-list", language: "ml" });
    const { url, body } = speechCall(f);
    expect(url.endsWith("/v1/text-to-speech/EXAVITQu4vr4xnSDxMaL")).toBe(true);
    expect(body.model_id).toBe("eleven_flash_v2_5");
  });

  it("ignores ELEVENLABS_VOICE_ID: the list owns the free voice", async () => {
    const f = stub();
    await ask({ text: "hi" }, { ELEVENLABS_VOICE_ID: "21m00Tcm4TlvDq8ikWAM" });
    expect(speechCall(f).url.endsWith("/v1/text-to-speech/EXAVITQu4vr4xnSDxMaL")).toBe(true);
  });

  it("picks Flash only for the languages the multilingual model does not speak", () => {
    for (const code of ["te", "bn", "mr", "kn", "ml", "ur"]) expect(accountSpeechModel(code)).toBe("eleven_flash_v2_5");
    for (const code of ["en", "hi", "ta", "zh", undefined, "xx", 7]) expect(accountSpeechModel(code)).toBe("eleven_multilingual_v2");
  });
});

describe("the free voice played as it arrives", () => {
  const ask = (body: object, extraEnv: Record<string, string> = {}) =>
    app(new MemorySpendLedger()).request("/tts", { method: "POST", body: JSON.stringify(body) }, { ...env, ...extraEnv });

  it("streams 24 kHz PCM from ElevenLabs when the app asks for a stream", async () => {
    const f = stub();
    const res = await ask({ text: "hi", voice_id: "JBFqnCBsd6RMkjVDRZzb", language: "en", stream: true });
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("audio/pcm;rate=24000");
    expect(new Uint8Array(await res.arrayBuffer())).toEqual(new Uint8Array([1, 2, 3]));
    const url = String(f.mock.calls[0][0]);
    expect(url).toBe("https://api.elevenlabs.io/v1/text-to-speech/JBFqnCBsd6RMkjVDRZzb/stream?output_format=pcm_24000");
  });

  it("answers a request without stream exactly as before: a whole MP3", async () => {
    const f = stub();
    const res = await ask({ text: "hi", voice_id: "JBFqnCBsd6RMkjVDRZzb" });
    expect(res.headers.get("content-type")).toBe("audio/mpeg");
    expect(String(f.mock.calls[0][0])).toBe("https://api.elevenlabs.io/v1/text-to-speech/JBFqnCBsd6RMkjVDRZzb");
  });

  it("asks OpenAI for PCM too when ElevenLabs fails during a stream request", async () => {
    const log = vi.spyOn(console, "error").mockImplementation(() => {});
    const f = vi.fn(async (url: string) =>
      url.includes("text-to-speech") ? new Response("busy", { status: 503 }) : new Response(new Uint8Array([7, 8]), { headers: { "content-type": "audio/pcm" } }));
    vi.stubGlobal("fetch", f);
    const res = await ask({ text: "Hello.", stream: true }, { OPENAI_API_KEY: "sk-test" });
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("audio/pcm;rate=24000");
    const speech = f.mock.calls.find(([url]) => String(url).endsWith("/audio/speech"))!;
    expect(JSON.parse((speech as unknown as [string, RequestInit])[1].body as string).response_format).toBe("pcm");
    log.mockRestore();
  });
});
