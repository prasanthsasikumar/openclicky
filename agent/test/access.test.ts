import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { describe, expect, it } from "vitest";
import { PROFILE_ID, effectiveAccess, parseAccess, readThreadAccess, recordWebThread, renderPermissionProfiles, secretPaths, usesPermissionProfiles } from "../src/access.js";
import { threadPermissions } from "../src/codex.js";
import { ensureCodexHome, renderCodexConfig } from "../src/codexHome.js";
import { resolveConfig } from "../src/config.js";

const vars = { home: "/Users/x", workspace: "/Users/x/OpenClicky", root: "/Applications/OpenClicky.app/Contents/Resources", userSkillsDir: "/Users/x/.openclicky/skills", writableRoots: ["/Users/x"] };

/** The lines of one profile's section, from its header to the next blank line or section of another profile. */
function section(out: string, header: string): string[] {
  const lines = out.split("\n");
  const start = lines.indexOf(header);
  expect(start).toBeGreaterThanOrEqual(0);
  const rest = lines.slice(start + 1);
  const end = rest.findIndex((line) => line.startsWith("[") || line === "");
  return end === -1 ? rest : rest.slice(0, end);
}

describe("access", () => {
  it("is files unless web is asked for by name", () => {
    expect(parseAccess(undefined)).toBe("files");
    expect(parseAccess("")).toBe("files");
    expect(parseAccess("everything")).toBe("files");
    expect(parseAccess(" Web ")).toBe("web");
    expect(resolveConfig({}, { HOME: "/Users/x" }).access).toBe("files");
    expect(resolveConfig({}, { HOME: "/Users/x", OPENCLICKY_ACCESS: "web" }).access).toBe("web");
  });

  it("gives a web job the network and the work folder, and not the home folder", () => {
    const out = renderPermissionProfiles(vars);
    const filesystem = section(out, `[permissions.${PROFILE_ID.web}.filesystem]`);
    expect(filesystem).toContain('"/Users/x" = "deny"');
    expect(filesystem).toContain('"/Volumes" = "deny"');
    expect(filesystem).toContain('"/Users/x/OpenClicky" = "write"');
    expect(filesystem).toContain('"/Users/x/.openclicky/skills" = "read"');
    // Nothing else under the home folder is writable, and no data folder is readable.
    expect(filesystem.filter((line) => line.endsWith('= "write"'))).toEqual(['"/Users/x/OpenClicky" = "write"', '":tmpdir" = "write"', '"/tmp" = "write"']);
    expect(filesystem.join("\n")).not.toMatch(/Documents|Desktop|Downloads|Library/);
    expect(section(out, `[permissions.${PROFILE_ID.web}.network]`)).toEqual(["enabled = true"]);
  });

  it("gives a files job the person's folders, no network, and no secrets", () => {
    const out = renderPermissionProfiles(vars);
    const filesystem = section(out, `[permissions.${PROFILE_ID.files}.filesystem]`);
    expect(filesystem).toContain('"/Users/x" = "write"');
    expect(filesystem).toContain('"/Users/x/OpenClicky" = "write"');
    for (const secret of ["/Users/x/.ssh", "/Users/x/.openclicky/shell.json*", "/Users/x/**/.env*", "/Users/x/Library/Keychains"]) {
      expect(filesystem).toContain(`${JSON.stringify(secret)} = "deny"`);
    }
    expect(secretPaths("/Users/x").every((p) => p.startsWith("/Users/x/"))).toBe(true);
    // No network section at all: a profile without one has no network.
    expect(out).not.toContain(`[permissions.${PROFILE_ID.files}.network]`);
  });

  it("writes only the workspace when no other root is configured", () => {
    const filesystem = section(renderPermissionProfiles({ ...vars, writableRoots: [] }), `[permissions.${PROFILE_ID.files}.filesystem]`);
    expect(filesystem.filter((line) => line.endsWith('= "write"'))).toEqual(['"/Users/x/OpenClicky" = "write"', '":tmpdir" = "write"', '"/tmp" = "write"']);
  });

  it("runs a thread under its profile on macOS and under the old sandbox elsewhere", () => {
    expect(usesPermissionProfiles("darwin")).toBe(true);
    expect(threadPermissions("web", "darwin")).toEqual({ permissions: "openclicky-web" });
    expect(threadPermissions("files", "darwin")).toEqual({ permissions: "openclicky-files" });
    // Codex refuses `permissions` together with `sandbox`.
    expect(threadPermissions("web", "win32")).toEqual({ sandbox: "workspace-write" });
    expect(threadPermissions("files", "linux")).toEqual({ sandbox: "workspace-write" });
  });

  it("keeps a thread that has read the web a web thread", () => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "oc-access-"));
    try {
      expect(effectiveAccess("files", home, "t1")).toBe("files");
      recordWebThread(home, "t1");
      recordWebThread(home, "t1");
      expect(readThreadAccess(home, "t1")).toBe("web");
      // Resumed without the flag (a follow-up typed on the result card): still web.
      expect(effectiveAccess("files", home, "t1")).toBe("web");
      expect(effectiveAccess("files", home, "t2")).toBe("files");
      expect(effectiveAccess("files", home, undefined)).toBe("files");
      expect(effectiveAccess("web", home, "t2")).toBe("web");
      fs.writeFileSync(path.join(home, "thread-access.json"), "not json");
      expect(effectiveAccess("files", home, "t1")).toBe("files");
      recordWebThread(home, "t3");
      expect(readThreadAccess(home, "t3")).toBe("web");
    } finally {
      fs.rmSync(home, { recursive: true, force: true });
    }
  });

  it("fills the profiles into the config through their own placeholder, or leaves none", () => {
    const base = { root: "/r", backendUrl: "x", workspace: "/w", userSkillsActive: "/u/active" };
    const template = "{{DEFAULT_PERMISSIONS}}\n[a]\n{{PERMISSION_PROFILES}}\nb";
    const some = renderCodexConfig(template, { ...base, home: "/Users/x" });
    expect(some).toContain(`[permissions.${PROFILE_ID.web}]`);
    // Codex throws the whole config away when profiles are defined and no default is named; the
    // default is a top-level key, so it has to come before the first table.
    expect(some.startsWith(`default_permissions = "${PROFILE_ID.files}"\n[a]`)).toBe(true);
    const none = renderCodexConfig(template, base);
    expect(none).not.toContain("permissions");
    expect(none).not.toContain("{{");
  });

  it("starts a web job without screen control or connected accounts", () => {
    const home = fs.mkdtempSync(path.join(os.tmpdir(), "oc-access-"));
    try {
      const flags = { codexHome: path.join(home, "codex-home"), userSkillsDir: path.join(home, "skills"), cuaDriverBin: "/usr/local/bin/cua-driver", composioMcpUrl: "https://mcp.example/x" };
      const read = (access: "web" | "files") => {
        const { configPath } = ensureCodexHome(resolveConfig({ ...flags, access }, { HOME: home }));
        return fs.readFileSync(configPath, "utf8");
      };
      const files = read("files");
      // (The template's comments name both sections, so match whole lines.)
      expect(files).toMatch(/^\[mcp_servers\.computer-use\]$/m);
      expect(files).toMatch(/^\[mcp_servers\.composio\]$/m);
      const web = read("web");
      expect(web).not.toMatch(/^\[mcp_servers\.computer-use\]$/m);
      expect(web).not.toMatch(/^\[mcp_servers\.composio\]$/m);
    } finally {
      fs.rmSync(home, { recursive: true, force: true });
    }
  });
});
