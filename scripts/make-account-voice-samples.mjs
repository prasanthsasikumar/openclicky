#!/usr/bin/env node
// Records the short sample each free voice plays in Settings and copies the voice list into the
// Mac and Windows apps. Run after changing config/account-voices.json:
//   node scripts/make-account-voice-samples.mjs            # every voice
//   node scripts/make-account-voice-samples.mjs --only <id> # one voice
// Reads ELEVENLABS_API_KEY from backend/.dev.vars (or the environment); never prints it.
// `npm run check:voices` confirms the result.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SOURCE = path.join(root, "config/account-voices.json");
const APP_FOLDERS = ["macos/OpenClicky/OpenClicky/AccountVoices", "windows/src/OpenClicky.Windows/Assets/AccountVoices"]
  .map((folder) => path.join(root, folder));
const MODEL = "eleven_multilingual_v2";

function apiKey() {
  if (process.env.ELEVENLABS_API_KEY) return process.env.ELEVENLABS_API_KEY;
  const vars = fs.readFileSync(path.join(root, "backend/.dev.vars"), "utf8");
  const line = vars.split("\n").find((l) => l.startsWith("ELEVENLABS_API_KEY="));
  if (!line) throw new Error("ELEVENLABS_API_KEY is not in backend/.dev.vars or the environment");
  return line.slice("ELEVENLABS_API_KEY=".length).trim().replace(/^"|"$/g, "");
}

const sampleText = (name) => `Hi, I'm ${name}. Ask me anything about your screen and I'll talk you through it.`;

const only = process.argv.includes("--only") ? process.argv[process.argv.indexOf("--only") + 1] : undefined;
const source = fs.readFileSync(SOURCE);
const { voices } = JSON.parse(source.toString("utf8"));
const key = apiKey();

for (const folder of APP_FOLDERS) {
  fs.mkdirSync(folder, { recursive: true });
  fs.writeFileSync(path.join(folder, "account-voices.json"), source);
}
for (const voice of voices.filter((v) => !only || v.id === only)) {
  const response = await fetch(`https://api.elevenlabs.io/v1/text-to-speech/${voice.id}?output_format=mp3_44100_64`, {
    method: "POST",
    headers: { "xi-api-key": key, "content-type": "application/json", accept: "audio/mpeg" },
    body: JSON.stringify({ text: sampleText(voice.name), model_id: MODEL, voice_settings: { stability: 0.5, similarity_boost: 0.75 } }),
  });
  if (!response.ok) throw new Error(`${voice.name}: ElevenLabs answered ${response.status}`);
  const audio = Buffer.from(await response.arrayBuffer());
  for (const folder of APP_FOLDERS) fs.writeFileSync(path.join(folder, `${voice.id}.mp3`), audio);
  console.log(`${voice.name}: ${Math.round(audio.length / 1024)} KB`);
}
