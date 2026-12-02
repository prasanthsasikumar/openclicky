#!/usr/bin/env node
// Checks that the free voice's list is the same everywhere: config/account-voices.json is the
// source, the Mac and Windows apps bundle byte-identical copies, the backend mirrors its ids in
// backend/src/accountVoices.ts, and each voice has a sample mp3 in both apps. Regenerate copies and
// samples with scripts/make-account-voice-samples.mjs. Run with `npm run check:voices`; CI runs it.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
export const SOURCE = "config/account-voices.json";
export const APP_FOLDERS = [
  "macos/OpenClicky/OpenClicky/AccountVoices",
  "windows/src/OpenClicky.Windows/Assets/AccountVoices",
];

const problems = [];
const source = fs.readFileSync(path.join(root, SOURCE));
const list = JSON.parse(source.toString("utf8"));
const ids = list.voices.map((voice) => voice.id);

if (!ids.includes(list.default)) problems.push(`${SOURCE}: default ${list.default} is not in voices`);
if (new Set(ids).size !== ids.length) problems.push(`${SOURCE}: a voice is listed twice`);

const backendSource = fs.readFileSync(path.join(root, "backend/src/accountVoices.ts"), "utf8");
const listBlock = backendSource.match(/ACCOUNT_VOICE_IDS[^=]*=\s*\[([\s\S]*?)\];/)?.[1] ?? "";
const backendIds = [...listBlock.matchAll(/"([A-Za-z0-9]+)"/g)].map((m) => m[1]);
if (backendIds.join() !== ids.join()) problems.push("backend/src/accountVoices.ts: ACCOUNT_VOICE_IDS differs from the list");
if (!backendSource.includes(`DEFAULT_ACCOUNT_VOICE_ID = "${list.default}"`)) problems.push("backend/src/accountVoices.ts: default differs");

for (const folder of APP_FOLDERS) {
  const copy = path.join(root, folder, "account-voices.json");
  if (!fs.existsSync(copy)) problems.push(`${folder}/account-voices.json is missing`);
  else if (!fs.readFileSync(copy).equals(source)) problems.push(`${folder}/account-voices.json differs from ${SOURCE}`);
  for (const id of ids) {
    if (!fs.existsSync(path.join(root, folder, `${id}.mp3`))) problems.push(`${folder}/${id}.mp3 is missing`);
  }
}

if (problems.length) {
  console.error(`check:voices found ${problems.length} problem(s):\n- ${problems.join("\n- ")}`);
  process.exit(1);
}
console.log(`check:voices: ${ids.length} voices match in the backend, Mac and Windows`);
