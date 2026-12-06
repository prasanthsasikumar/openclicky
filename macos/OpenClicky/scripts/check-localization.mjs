#!/usr/bin/env node
// Every line of the screen language, checked from the shell: the Swift sources are the source of
// truth for which words exist (`L.t("…")` / `L.f("…")` hold the English copy), and the bundled
// dictionaries have to match them in both directions. Run with `npm run lint:source`.
//
// Three things fail a merge here, and only these:
//  - a dictionary that does not parse, repeats a key, or leaves a translation empty;
//  - an `L.t`/`L.f` key built with interpolation (`L.t("Saved \(count)")`), which can never match a
//    static JSON key, so that line would silently stay English in every language;
//  - a key in the code with no translation, or an entry nothing uses (the copy changed, or a row
//    was deleted and its translation left behind).
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const scriptDirectory = path.dirname(fileURLToPath(import.meta.url));
const appSourceDirectory = path.resolve(scriptDirectory, "..", "OpenClicky");
const localizationDirectory = path.join(appSourceDirectory, "Localization");

const problems = [];

/** Every `.swift` file under `directory`, recursively. */
function swiftFilesUnder(directory) {
  const found = [];
  for (const entry of fs.readdirSync(directory, { withFileTypes: true })) {
    const entryPath = path.join(directory, entry.name);
    if (entry.isDirectory()) found.push(...swiftFilesUnder(entryPath));
    else if (entry.isFile() && entry.name.endsWith(".swift")) found.push(entryPath);
  }
  return found;
}

/**
 * The source with its comments blanked out and string literals kept, so a `// L.t("Gone")` is not
 * counted as a call while `"https://…"` inside a string is not read as a comment.
 */
function withoutComments(source) {
  let result = "";
  let index = 0;
  let inString = false;
  let inMultilineString = false;
  while (index < source.length) {
    const character = source[index];
    const nextCharacter = source[index + 1];
    if (inMultilineString) {
      if (source.startsWith('"""', index)) {
        inMultilineString = false;
        result += '"""';
        index += 3;
        continue;
      }
      result += character;
      index += 1;
      continue;
    }
    if (inString) {
      if (character === "\\") {
        result += source.slice(index, index + 2);
        index += 2;
        continue;
      }
      if (character === '"') inString = false;
      result += character;
      index += 1;
      continue;
    }
    if (source.startsWith('"""', index)) {
      inMultilineString = true;
      result += '"""';
      index += 3;
      continue;
    }
    if (character === '"') {
      inString = true;
      result += character;
      index += 1;
      continue;
    }
    if (character === "/" && nextCharacter === "/") {
      while (index < source.length && source[index] !== "\n") index += 1;
      continue;
    }
    if (character === "/" && nextCharacter === "*") {
      index += 2;
      while (index < source.length && !source.startsWith("*/", index)) index += 1;
      index += 2;
      continue;
    }
    result += character;
    index += 1;
  }
  return result;
}

/** The keys a Swift file uses in `L.t(…)`, `L.f(…)`, and literal `L.sentence(…)`. */
function localizationCallsIn(source) {
  const keys = [];
  const interpolatedKeys = [];
  const callPattern = /L\.(?:t|f|sentence)\(\s*"((?:[^"\\]|\\.)*)"/g;
  for (const match of source.matchAll(callPattern)) {
    const literal = match[1];
    if (literal.includes("\\(")) interpolatedKeys.push(literal);
    else keys.push(unescapeSwiftLiteral(literal));
  }
  return { keys, interpolatedKeys };
}

/** A Swift string literal's text, for the escapes the copy actually uses. */
function unescapeSwiftLiteral(literal) {
  return literal
    .replaceAll('\\"', '"')
    .replaceAll("\\n", "\n")
    .replaceAll("\\t", "\t")
    .replaceAll("\\\\", "\\");
}

/** Whether the raw JSON text repeats a key at its top level (JSON.parse keeps the last silently). */
function duplicateKeysIn(rawJson) {
  const keys = [];
  let depth = 0;
  let index = 0;
  let keyJustRead = null;
  while (index < rawJson.length) {
    const character = rawJson[index];
    if (character === '"') {
      let end = index + 1;
      while (end < rawJson.length && rawJson[end] !== '"') {
        if (rawJson[end] === "\\") end += 1;
        end += 1;
      }
      const text = JSON.parse(rawJson.slice(index, end + 1));
      index = end + 1;
      let lookahead = index;
      while (lookahead < rawJson.length && /\s/.test(rawJson[lookahead])) lookahead += 1;
      if (depth === 1 && rawJson[lookahead] === ":") keyJustRead = text;
      continue;
    }
    if (character === "{") depth += 1;
    if (character === "}") depth -= 1;
    if (character === "," || character === "}") keyJustRead = null;
    if (character === ":" && keyJustRead !== null) {
      keys.push(keyJustRead);
      keyJustRead = null;
    }
    index += 1;
  }
  return keys.filter((key, position) => keys.indexOf(key) !== position);
}

const runtimeSource = withoutComments(fs.readFileSync(path.join(localizationDirectory, "L.swift"), "utf8"));
const translatedMatch = /static let translated[^=]*=\s*\[([^\]]*)\]/.exec(runtimeSource);
const listedLanguages = new Set(
  [...(translatedMatch?.[1] ?? "").matchAll(/"((?:[^"\\]|\\.)*)"/g)].map((match) => unescapeSwiftLiteral(match[1])),
);

function languageCodeForDictionaryFile(fileName) {
  const baseName = fileName.slice(0, -".json".length);
  if (listedLanguages.has(baseName)) return baseName;
  for (const listed of listedLanguages) {
    if (baseName.startsWith(`${listed}-`)) return listed;
  }
  return baseName;
}

const dictionaries = new Map();
const dictionaryFiles = fs.existsSync(localizationDirectory)
  ? fs.readdirSync(localizationDirectory).filter((name) => name.endsWith(".json")).sort()
  : [];
if (dictionaryFiles.length === 0) problems.push(`no dictionaries in ${path.relative(process.cwd(), localizationDirectory)}`);
for (const fileName of dictionaryFiles) {
  const filePath = path.join(localizationDirectory, fileName);
  const languageCode = languageCodeForDictionaryFile(fileName);
  const rawJson = fs.readFileSync(filePath, "utf8");
  let words;
  try {
    words = JSON.parse(rawJson);
  } catch (error) {
    problems.push(`${fileName}: does not parse (${error.message})`);
    continue;
  }
  if (words === null || typeof words !== "object" || Array.isArray(words)) {
    problems.push(`${fileName}: should be one JSON object of English text to its translation`);
    continue;
  }
  for (const duplicateKey of new Set(duplicateKeysIn(rawJson))) {
    problems.push(`${fileName}: "${duplicateKey}" appears more than once`);
  }
  const mergedWords = dictionaries.get(languageCode) ?? {};
  for (const [english, translation] of Object.entries(words)) {
    if (typeof translation !== "string") problems.push(`${fileName}: "${english}" is not a string`);
    else if (translation.trim() === "") problems.push(`${fileName}: "${english}" has no translation`);
    if (Object.hasOwn(mergedWords, english)) problems.push(`${fileName}: "${english}" duplicates a key already defined for ${languageCode}`);
    mergedWords[english] = translation;
  }
  dictionaries.set(languageCode, mergedWords);
}

const usedKeys = new Set();
for (const filePath of swiftFilesUnder(appSourceDirectory)) {
  const source = withoutComments(fs.readFileSync(filePath, "utf8"));
  const { keys, interpolatedKeys } = localizationCallsIn(source);
  const relativePath = path.relative(appSourceDirectory, filePath);
  for (const interpolatedKey of interpolatedKeys) {
    problems.push(`${relativePath}: L.t/L.f key has interpolation, so no dictionary can match it: "${interpolatedKey}"`);
  }
  for (const key of keys) usedKeys.add(key);
}

for (const [languageCode, words] of dictionaries) {
  for (const key of usedKeys) {
    if (!Object.hasOwn(words, key)) problems.push(`${languageCode}.json: no translation for "${key}"`);
  }
  for (const key of Object.keys(words)) {
    if (!usedKeys.has(key)) problems.push(`${languageCode}.json: "${key}" is not used by any L.t/L.f call`);
  }
}

/// A dictionary file nobody listed in `L.translated` is never loaded, so the language silently
/// reads in English. `L.translated` and the folder have to name the same languages.
for (const languageCode of dictionaries.keys()) {
  if (!listedLanguages.has(languageCode)) problems.push(`L.translated does not list "${languageCode}", so ${languageCode}.json is never read`);
}
for (const languageCode of listedLanguages) {
  if (!dictionaries.has(languageCode)) problems.push(`L.translated lists "${languageCode}" but Localization/${languageCode}.json does not exist`);
}

if (problems.length > 0) {
  for (const problem of problems) console.log(`✗ ${problem}`);
  console.log(`${problems.length} localization problem(s)`);
  process.exit(1);
}
console.log(`localization holds (${dictionaries.size} dictionary(s), ${usedKeys.size} key(s))`);
