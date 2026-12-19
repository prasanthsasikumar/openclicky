import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { parseAccess, type AccessMode } from "./access.js";

export interface AgentConfig {
  /** OpenClicky backend base URL (no trailing slash). */
  backendUrl: string;
  /** Supabase JWT or exchanged session token presented to the backend. */
  token?: string;
  /** Isolated CODEX_HOME. Stable across runs so threads can be resumed. */
  codexHome: string;
  /** Codex binary (name on PATH or absolute path). */
  codexBin: string;
  /** Directory the agent works in. */
  workspace: string;
  /** Directories outside the workspace that Codex's workspace-write sandbox may write to.
   *  Empty means the workspace only (Codex's own default). */
  writableRoots: string[];
  /** The person's home folder: what a `web` job may not read (access.ts). */
  home: string;
  /** What a job may touch: the person's folders without the network, or the web with only the work folder. */
  access: AccessMode;
  /** Optional model override for Codex runs. */
  model?: string;
  /** Repo root (contains skills/ and config/). */
  root: string;
  verbose: boolean;
  /** Composio MCP server URL; when set, the `composio` MCP server is rendered into the Codex config. */
  composioMcpUrl?: string;
  /** Composio consumer API key (`ck_…`, dashboard.composio.dev); sent as `x-consumer-api-key`. Without it
   *  Codex's MCP OAuth login (`codex mcp login composio`) authenticates the server. */
  composioApiKey?: string;
  /** Path to cua-driver; when set, the `computer-use` MCP server is rendered into the Codex config. */
  cuaDriverBin?: string;
  /** ffmpeg binary used for microphone capture in the voice lane. */
  ffmpegBin: string;
  /** The user's skill library root (library/, active/, activations.json). Shared with the macOS app. */
  userSkillsDir: string;
  /** The user's own OpenAI key (bring your own key): sent to the backend per request, never stored there. */
  openaiApiKey?: string;
  /** Optional Anthropic key for the Claude lanes when bringing your own keys. */
  anthropicApiKey?: string;
  /** Wall-clock cap (ms) on a single CodexAgent.run() turn before it rejects instead of hanging
   *  forever on a Codex bug that never emits a terminal event. See codex.ts DEFAULT_RUN_TIMEOUT_MS. */
  runTimeoutMs: number;
}

/** Repo root: agent/src/config.ts or agent/dist/config.js → ../../ */
export function repoRoot(): string {
  return path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..", "..");
}

const stripSlash = (u: string) => u.replace(/\/+$/, "");

/** `~/Desktop, /Volumes/Work` → absolute paths. Undefined means the default (the home folder). */
function parseWritableRoots(value: string | undefined, home: string): string[] {
  if (value === undefined) return [home];
  return value
    .split(",")
    .map((entry) => entry.trim())
    .filter((entry) => entry.length > 0)
    .map((entry) => path.resolve(entry.startsWith("~") ? path.join(home, entry.slice(1)) : entry));
}

/**
 * Where cua-driver is, so the `computer-use` MCP server is actually rendered. Without this the
 * agent's instructions advertise Computer Use while no such server is attached, and the model
 * spends turns enumerating MCP resources looking for it before falling back to the shell.
 * An explicit CUA_DRIVER_BIN wins; an explicit empty string disables it.
 */
function resolveCuaDriverBin(configured: string | undefined, home: string): string | undefined {
  if (configured !== undefined) return configured === "" ? undefined : configured;
  const candidates = [
    path.join(home, ".local", "bin", "cua-driver"),
    "/Applications/CuaDriver.app/Contents/MacOS/cua-driver",
  ];
  return candidates.find((candidate) => {
    try {
      fs.accessSync(candidate, fs.constants.X_OK);
      return true;
    } catch {
      return false;
    }
  });
}

/** Flags win over env, env over defaults. */
export function resolveConfig(flags: Partial<AgentConfig> = {}, env: NodeJS.ProcessEnv = process.env): AgentConfig {
  const home = env.HOME ?? os.homedir();
  return {
    backendUrl: stripSlash(flags.backendUrl ?? env.OPENCLICKY_BACKEND_URL ?? env.BACKEND_URL ?? "https://api.openclicky.org"),
    token: flags.token ?? env.OPENCLICKY_TOKEN ?? undefined,
    codexHome: flags.codexHome ?? env.OPENCLICKY_CODEX_HOME ?? path.join(home, ".openclicky", "codex-home"),
    codexBin: flags.codexBin ?? env.OPENCLICKY_CODEX_BIN ?? "codex",
    workspace: path.resolve(flags.workspace ?? env.OPENCLICKY_WORKSPACE ?? process.cwd()),
    // The whole home folder by default: an assistant asked to "make a folder on the Desktop" or
    // "save this to Downloads" has to be able to write there, and a workspace-only sandbox refuses
    // silently (it cannot ask to escalate — the headless runs use approvalPolicy "never").
    // `OPENCLICKY_WRITABLE_ROOTS` (comma-separated, `~` allowed) narrows or widens it; empty means
    // the workspace only.
    writableRoots: flags.writableRoots ?? parseWritableRoots(env.OPENCLICKY_WRITABLE_ROOTS, home),
    home,
    access: flags.access ?? parseAccess(env.OPENCLICKY_ACCESS),
    model: flags.model ?? env.OPENCLICKY_MODEL ?? undefined,
    root: flags.root ?? repoRoot(),
    verbose: flags.verbose ?? env.OPENCLICKY_VERBOSE === "1",
    composioMcpUrl: flags.composioMcpUrl ?? env.COMPOSIO_MCP_URL ?? undefined,
    composioApiKey: flags.composioApiKey ?? env.COMPOSIO_API_KEY ?? undefined,
    cuaDriverBin: flags.cuaDriverBin ?? resolveCuaDriverBin(env.CUA_DRIVER_BIN, home),
    ffmpegBin: flags.ffmpegBin ?? env.OPENCLICKY_FFMPEG_BIN ?? "ffmpeg",
    userSkillsDir: path.resolve(flags.userSkillsDir ?? env.OPENCLICKY_USER_SKILLS_DIR ?? path.join(home, ".openclicky", "skills")),
    openaiApiKey: flags.openaiApiKey ?? env.OPENCLICKY_OPENAI_KEY ?? undefined,
    anthropicApiKey: flags.anthropicApiKey ?? env.OPENCLICKY_ANTHROPIC_KEY ?? undefined,
    // 10 minutes by default (see codex.ts DEFAULT_RUN_TIMEOUT_MS): long enough for any real agent
    // task, short enough that a Codex bug which never emits a terminal event can't hang forever.
    runTimeoutMs: flags.runTimeoutMs ?? parsePositiveInt(env.OPENCLICKY_RUN_TIMEOUT_MS) ?? 10 * 60 * 1000,
  };
}

/** A positive integer from an env var, or undefined if unset/not a positive integer. */
function parsePositiveInt(value: string | undefined): number | undefined {
  if (!value) return undefined;
  const n = Number(value);
  return Number.isFinite(n) && n > 0 ? n : undefined;
}
