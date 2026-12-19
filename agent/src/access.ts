import fs from "node:fs";
import path from "node:path";

/**
 * What a job may touch. A job is never given all three of: pages from the web (anyone can write
 * one, and a page can carry instructions meant for the agent), the person's own files, and a way
 * to send data out. Any two are safe enough to run unattended; all three is how a page talks an
 * agent into mailing somebody's keys away.
 *
 *  - `files`: the person's folders, no network. "Make a folder on my Desktop", "tidy Downloads".
 *    Nothing read can leave, and nothing from outside comes in. Secrets are unreadable even so.
 *  - `web`: the network, and only the work folder. Research and reports. The home folder cannot be
 *    read at all, so there is nothing for a hostile page to ask for.
 *
 * Enforced by Codex's permission profiles (the macOS sandbox), not by asking the model nicely.
 */
export type AccessMode = "files" | "web";

export const PROFILE_ID: Record<AccessMode, string> = { files: "openclicky-files", web: "openclicky-web" };

/** Anything that is not exactly "web" is `files`: the narrower network is the default. */
export function parseAccess(value: string | undefined): AccessMode {
  return value?.trim().toLowerCase() === "web" ? "web" : "files";
}

/**
 * Profiles are used where they have been proven: the macOS sandbox. Elsewhere threads keep Codex's
 * `workspace-write` sandbox with its network off, as before (so a `web` job there has no web yet).
 */
export function usesPermissionProfiles(platform: NodeJS.Platform = process.platform): boolean {
  return platform === "darwin";
}

export interface ProfileVars {
  home: string;
  workspace: string;
  /** The OpenClicky checkout or bundle: its `skills/` must stay readable. */
  root: string;
  userSkillsDir: string;
  /** Where a `files` job may write besides the workspace. */
  writableRoots: string[];
}

/** Never readable by any job, whatever else it may read: keys, tokens, browser sessions. */
export function secretPaths(home: string): string[] {
  const at = (...parts: string[]) => path.join(home, ...parts);
  return [
    at(".ssh"),
    at(".aws"),
    at(".gnupg"),
    at(".kube"),
    at(".docker", "config.json"),
    at(".netrc"),
    at(".npmrc"),
    at(".config", "gh"),
    at(".config", "gcloud"),
    at(".codex", "auth.json"),
    at(".claude", ".credentials.json"),
    // OpenClicky's own keys and session token, and their backups.
    at(".openclicky", "shell.json*"),
    at(".openclicky", "secrets-backup"),
    at(".openclicky", "codex-home", "auth.json"),
    at("Library", "Keychains"),
    at("Library", "Cookies"),
    at("Library", "Application Support", "Google", "Chrome"),
    at("Library", "Application Support", "Firefox"),
    at("Library", "Application Support", "Arc"),
    at("Library", "Application Support", "BraveSoftware"),
    at("Library", "Application Support", "Microsoft Edge"),
    at("Library", "Safari"),
    at("**", ".env*"),
    at("**", "*.pem"),
    at("**", "*.p8"),
    at("**", "*.p12"),
  ];
}

/** Under the home folder, the only places a `web` job's commands may read: tools, never data. */
function toolPaths(v: ProfileVars): string[] {
  const at = (...parts: string[]) => path.join(v.home, ...parts);
  return [
    path.join(v.root, "skills"),
    v.userSkillsDir,
    at(".local", "bin"),
    at(".local", "lib"),
    at(".nvm", "versions"),
    at(".volta", "bin"),
    at(".bun", "bin"),
    at(".cargo", "bin"),
    at(".pyenv", "versions"),
  ];
}

const key = (p: string) => JSON.stringify(p);

/**
 * TOML for the two profiles. In a profile the more specific path wins and `deny` beats `write`
 * beats `read` on a tie, so "home is denied, the work folder inside it is writable" holds.
 */
export function renderPermissionProfiles(v: ProfileVars): string {
  const temp = ['":tmpdir" = "write"', '"/tmp" = "write"'];
  const web = [
    `[permissions.${PROFILE_ID.web}]`,
    'description = "The web and the work folder only. The home folder cannot be read."',
    'extends = ":read-only"',
    `[permissions.${PROFILE_ID.web}.filesystem]`,
    `${key(v.home)} = "deny"`,
    '"/Volumes" = "deny"',
    ...toolPaths(v).map((p) => `${key(p)} = "read"`),
    `${key(v.workspace)} = "write"`,
    ...temp,
    `[permissions.${PROFILE_ID.web}.network]`,
    "enabled = true",
  ];
  const writable = [...new Set([...v.writableRoots, v.workspace])];
  const files = [
    `[permissions.${PROFILE_ID.files}]`,
    'description = "The person\'s folders, no network. Keys and browser data cannot be read."',
    'extends = ":read-only"',
    `[permissions.${PROFILE_ID.files}.filesystem]`,
    ...writable.map((p) => `${key(p)} = "write"`),
    ...temp,
    ...secretPaths(v.home).map((p) => `${key(p)} = "deny"`),
  ];
  return [...web, "", ...files].join("\n");
}

// A thread that has read the web stays a web thread. Resumed as `files` it would carry whatever a
// page told it into a run that can change the person's folders.

const threadAccessFile = (codexHome: string) => path.join(codexHome, "thread-access.json");

export function readThreadAccess(codexHome: string, threadId: string): AccessMode | undefined {
  try {
    const all = JSON.parse(fs.readFileSync(threadAccessFile(codexHome), "utf8")) as Record<string, string>;
    return all[threadId] === "web" ? "web" : undefined;
  } catch {
    return undefined;
  }
}

export function recordWebThread(codexHome: string, threadId: string): void {
  let all: Record<string, string> = {};
  try {
    all = JSON.parse(fs.readFileSync(threadAccessFile(codexHome), "utf8")) as Record<string, string>;
  } catch {
    // First web thread, or an unreadable file: start again.
  }
  if (all[threadId] === "web") return;
  all[threadId] = "web";
  fs.mkdirSync(codexHome, { recursive: true });
  fs.writeFileSync(threadAccessFile(codexHome), JSON.stringify(all, null, 2));
}

/** The access a run gets: what was asked, except that a web thread is always resumed as web. */
export function effectiveAccess(asked: AccessMode, codexHome: string, threadId: string | undefined): AccessMode {
  if (threadId && readThreadAccess(codexHome, threadId) === "web") return "web";
  return asked;
}
