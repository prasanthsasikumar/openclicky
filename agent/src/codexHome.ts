import fs from "node:fs";
import path from "node:path";
import type { AgentConfig } from "./config.js";
import { activeDir, syncActiveDir } from "./skillsLibrary.js";
import { OPENAI_DIRECT_BASE } from "./providerRoute.js";

export interface RenderVars {
  root: string;
  backendUrl: string;
  workspace: string;
  model?: string;
  composioMcpUrl?: string;
  composioApiKey?: string;
  cuaDriverBin?: string;
  /** Directory of symlinks to the user's activated skills (see skillsLibrary.ts). */
  userSkillsActive: string;
  /** Directories outside the workspace Codex's sandbox may write to; empty leaves the workspace alone writable. */
  writableRoots?: string[];
  /**
   * The person's own OpenAI key is set (OPENCLICKY_OPENAI_KEY): Codex calls OpenAI directly with it
   * instead of the OpenClicky backend. The key itself is never written into config.toml.
   */
  ownOpenAIKey?: boolean;
}

const tomlString = (s: string) => JSON.stringify(s);

/**
 * Escaped contents of a TOML basic string, without the surrounding quotes. The template embeds
 * {{OPENCLICKY_ROOT}}, {{WORKSPACE}} and {{USER_SKILLS_ACTIVE}} inside its own literal quotes
 * (sometimes alongside more literal text, e.g. a root path followed by "/skills"), so substituting
 * `tomlString(v)` there would double-quote the value. TOML basic strings share JSON's escaping for
 * backslash, quote, and control characters, so stripping JSON.stringify's own quotes gives exactly
 * the escaped text the template's existing quotes need — turning an attacker- or user-influenced
 * path containing a `"` or `\` into safely-escaped text instead of broken or injected TOML.
 */
const tomlStringInner = (s: string) => tomlString(s).slice(1, -1);

/** TOML for the optional MCP servers (mirrors reference/codex-config.toml, keys stay server-side). */
export function renderMcpServers(v: Pick<RenderVars, "composioMcpUrl" | "composioApiKey" | "cuaDriverBin">): string {
  const blocks: string[] = [];
  if (v.composioMcpUrl) {
    blocks.push(
      [
        "[mcp_servers.composio]",
        `url = ${tomlString(v.composioMcpUrl)}`,
        // With a consumer key (COMPOSIO_API_KEY) Codex sends it as Composio's `x-consumer-api-key`
        // header. Without one the server is left to Codex's MCP OAuth: `codex mcp login composio`
        // (run once with this CODEX_HOME; `openclicky integrations login`) stores the token in
        // CODEX_HOME and Composio Connect's login page does the rest.
        ...(v.composioApiKey ? [`http_headers = { "x-consumer-api-key" = ${tomlString(v.composioApiKey)} }`] : []),
        // Codex starts the first turn without waiting for optional servers, so the model would see no
        // Composio tools on the turn that needs them; `required` makes it wait (and fail loudly).
        "required = true",
        // The headless doctrine auto-accepts approvals (the user's instruction is the approval); with
        // approval_policy = "never" Codex would otherwise auto-reject Composio's approval-gated tools.
        'default_tools_approval_mode = "approve"',
        "startup_timeout_sec = 30.0",
        "tool_timeout_sec = 120.0",
      ].join("\n"),
    );
  }
  if (v.cuaDriverBin) {
    blocks.push(
      [
        "[mcp_servers.computer-use]",
        `command = ${tomlString(v.cuaDriverBin)}`,
        'args = ["--socket"]',
        'env = { CUA_DRIVER_EMBEDDED = "1", CUA_DRIVER_RS_TELEMETRY_ENABLED = "false", CUA_DRIVER_RS_UPDATE_CHECK = "false" }',
        "startup_timeout_sec = 20.0",
      ].join("\n"),
    );
  }
  return blocks.join("\n\n");
}

/**
 * TOML for the `workspace-write` sandbox every thread runs in: the network, and the writable roots.
 *
 * The network is always on. Codex's sandbox turns it off unless told otherwise, and then every
 * command the agent runs (curl, gh, a fetch from a script) fails to resolve any host: a research
 * job comes back as "I could not reach the sources" on a Mac that is online. The agent is offered
 * as one that can read the web, so it has to be able to.
 *
 * The roots: the sandbox allows writes inside the thread's cwd and nothing else, so a request like
 * "make a folder on my Desktop" is refused, and with `approvalPolicy: "never"` (the headless
 * default) Codex cannot even ask to escalate; it just says it can't. These roots are what makes the
 * rest of the disk writable.
 */
export function renderSandboxWritableRoots(roots: string[] | undefined): string {
  const lines = ["[sandbox_workspace_write]", "network_access = true"];
  if (roots && roots.length > 0) lines.push(`writable_roots = [${roots.map(tomlString).join(", ")}]`);
  return lines.join("\n");
}

/** Own OpenAI key: straight to OpenAI on it. Otherwise the backend on the account's session token. */
export function renderProviderRoute(v: Pick<RenderVars, "backendUrl" | "ownOpenAIKey">): string {
  if (v.ownOpenAIKey) return [`base_url = ${tomlString(OPENAI_DIRECT_BASE)}`, 'env_key = "OPENCLICKY_OPENAI_KEY"'].join("\n");
  return [`base_url = ${tomlString(v.backendUrl.replace(/\/+$/, "") + "/v1")}`, 'env_key = "OPENCLICKY_SESSION_TOKEN"'].join("\n");
}

/** Fill the placeholders in config/codex-config.toml. */
export function renderCodexConfig(template: string, v: RenderVars): string {
  const modelLine = v.model ? `model = ${tomlString(v.model)}` : "";
  return template
    .replaceAll("{{MODEL_LINE}}", modelLine)
    .replaceAll("{{PROVIDER_ROUTE}}", renderProviderRoute(v))
    .replaceAll("{{OPENCLICKY_ROOT}}", tomlStringInner(v.root))
    .replaceAll("{{BACKEND_URL}}", v.backendUrl.replace(/\/+$/, ""))
    .replaceAll("{{WORKSPACE}}", tomlStringInner(v.workspace))
    .replaceAll("{{USER_SKILLS_ACTIVE}}", tomlStringInner(v.userSkillsActive))
    .replaceAll("{{MCP_SERVERS}}", renderMcpServers(v))
    .replaceAll("{{SANDBOX_WRITABLE_ROOTS}}", renderSandboxWritableRoots(v.writableRoots));
}

/**
 * Materialize the isolated CODEX_HOME: create the directory and (re)write config.toml from the
 * template so the backend URL, skills paths, MCP servers, and trusted workspace are always current.
 * Also syncs the user's `active/` skills dir so Codex sees exactly the activated skills.
 */
export function ensureCodexHome(cfg: AgentConfig): { configPath: string } {
  const templatePath = path.join(cfg.root, "config", "codex-config.toml");
  const template = fs.readFileSync(templatePath, "utf8");
  fs.mkdirSync(cfg.codexHome, { recursive: true });
  const configPath = path.join(cfg.codexHome, "config.toml");
  // A broken user skills dir must not stop the agent: warn and run with whatever active/ holds.
  try {
    syncActiveDir(cfg.userSkillsDir);
  } catch (e) {
    process.stderr.write(`warning: user skills not synced: ${(e as Error).message}\n`);
  }
  fs.writeFileSync(
    configPath,
    renderCodexConfig(template, {
      root: cfg.root,
      backendUrl: cfg.backendUrl,
      workspace: cfg.workspace,
      model: cfg.model,
      composioMcpUrl: cfg.composioMcpUrl,
      composioApiKey: cfg.composioApiKey,
      cuaDriverBin: cfg.cuaDriverBin,
      userSkillsActive: activeDir(cfg.userSkillsDir),
      writableRoots: cfg.writableRoots,
      ownOpenAIKey: Boolean(cfg.openaiApiKey),
    }),
  );
  return { configPath };
}
