#!/usr/bin/env node
// Checks that the local fast lane's vocabulary is the same everywhere: config/fast-lane-vocabulary.json
// is the source and each app bundles a byte-identical copy (design:
// docs/superpowers/specs/2026-12-20-local-fast-lane-design.md). Copy the source over a stale app
// copy to fix it. Run with `npm run check:fast-lane`; CI runs it.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const SOURCE = "config/fast-lane-vocabulary.json";
// The Windows client has no copy to check: OpenClicky.Core.csproj embeds the source file itself.
const APP_FOLDERS = ["macos/OpenClicky/OpenClicky/LocalLane"];

const problems = [];
const source = fs.readFileSync(path.join(root, SOURCE));
try {
  const vocabulary = JSON.parse(source.toString("utf8"));
  if (!Array.isArray(vocabulary.actions) || vocabulary.actions.length === 0) problems.push(`${SOURCE}: no actions`);
  // Screen requests (local pointing): each pattern says whether it clicks or shows.
  const screenPatterns = vocabulary.screen?.patterns;
  if (!Array.isArray(screenPatterns)) problems.push(`${SOURCE}: screen.patterns is missing`);
  else for (const entry of screenPatterns) {
    if (typeof entry.pattern !== "string" || !["click", "show"].includes(entry.intent)) {
      problems.push(`${SOURCE}: screen pattern ${JSON.stringify(entry)} needs a pattern and an intent of click or show`);
    }
  }
} catch (error) {
  problems.push(`${SOURCE}: does not parse (${error.message})`);
}
for (const folder of APP_FOLDERS) {
  const copyPath = path.join(root, folder, "fast-lane-vocabulary.json");
  if (!fs.existsSync(copyPath)) problems.push(`${folder}: fast-lane-vocabulary.json is missing`);
  else if (!fs.readFileSync(copyPath).equals(source)) problems.push(`${folder}/fast-lane-vocabulary.json differs from ${SOURCE}`);
}
if (problems.length > 0) {
  console.error(problems.join("\n"));
  process.exit(1);
}
