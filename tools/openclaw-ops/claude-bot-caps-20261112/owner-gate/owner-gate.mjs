#!/usr/bin/env node
// CLAUDE-BOT-CAPS-20261112 — PreToolUse owner-gate for the Telegram collab Claude session.
// Enforces Q2 (Hưng 12/11): only a delivery from Hưng (human, allowFrom; DM, or group without
// attached room-context) unlocks write / network / VPS tools. Everything else stays read/reply.
// Contract (Claude Code hooks): JSON on stdin; exit 0 = no opinion (normal permission flow),
// exit 2 = block, stderr is shown to Claude. Fail-closed on any error for elevated tools.
// CLAUDE-BOT-READ-20261201 (Hưng GO 01/12): read-only web + git reads are free for any trigger:
// WebSearch; WebFetch only https to an exact host in READ_WEB_HOSTS (= WebFetch allowlist in
// collab-settings.json); `git -C <dir> log|status|diff|show|branch|rev-parse` only inside
// ~/collab-bot or ~/repos. Any git command with --output (writes a file) still needs owner.
import { readFileSync } from "node:fs";
import { homedir } from "node:os";
import { resolve, sep } from "node:path";

const HOME = homedir();
const DEFAULT_TTL_MIN = 120;

// Never elevated: read-only, reply-only, or planning tools.
const SAFE_TOOLS = new Set([
  "Read",
  "Glob",
  "Grep",
  "LS",
  "NotebookRead",
  "TodoWrite",
  "TodoRead",
  "ExitPlanMode",
  "Task",
  "Agent",
  "ToolSearch",
  "ListMcpResourcesTool",
  "ReadMcpResourceTool",
  "mcp__plugin_telegram_telegram__reply",
  "mcp__plugin_telegram_telegram__react",
  "mcp__plugin_telegram_telegram__edit_message",
  "mcp__plugin_telegram_telegram__download_attachment",
]);
const WRITE_TOOLS = new Set(["Write", "Edit", "MultiEdit", "NotebookEdit"]);
// Tiny read-only Bash allowlist usable without owner trust. No shell metacharacters allowed.
const SAFE_BASH =
  /^(ls|pwd|wc|head|tail|cat|rg|grep|git (log|status|diff|show|branch|rev-parse))(\s|$)/;
const SHELL_META = /[;&|`$()<>\\\n\r]/;
const GIT_READ_C = /^git\s+-C\s+(\S+)\s+(log|status|diff|show|branch|rev-parse)(\s|$)/;
const GIT_OUTPUT_FLAG = /(^|\s)--output(=|\s|$)/;
const GIT_C_DIRS = [
  `${HOME}/collab-bot`,
  `${HOME}/repos`,
  "/home/claudebot/collab-bot",
  "/home/claudebot/repos",
];
const READ_WEB_HOSTS = new Set([
  "github.com",
  "api.github.com",
  "raw.githubusercontent.com",
  "registry.npmjs.org",
  "www.npmjs.com",
  "code.claude.com",
  "docs.claude.com",
  "docs.anthropic.com",
  "docs.openclaw.ai",
  "developer.mozilla.org",
  "nodejs.org",
  "pypi.org",
  "docs.python.org",
  "expo.dev",
  "docs.expo.dev",
  "firebase.google.com",
  "reactnative.dev",
]);

export function expandPath(p) {
  if (typeof p !== "string" || !p) {
    return null;
  }
  const e = p === "~" ? HOME : p.startsWith("~/") ? HOME + p.slice(1) : p;
  return resolve(e);
}

export function isUnder(p, dir) {
  return p === dir || p.startsWith(dir + sep);
}

// Exact-host match only (no endsWith). Unparsable URL, non-https, credentials or custom port -> owner.
export function isReadWebUrl(url) {
  let u;
  try {
    u = new URL(String(url ?? ""));
  } catch {
    return false;
  }
  return (
    u.protocol === "https:" &&
    !u.username &&
    !u.password &&
    !u.port &&
    READ_WEB_HOSTS.has(u.hostname.toLowerCase())
  );
}

// `git -C <dir> <read-subcommand>` with <dir> inside GIT_C_DIRS, no `..`, no quotes.
export function isSafeGitC(cmd) {
  const m = GIT_READ_C.exec(cmd);
  if (!m) {
    return false;
  }
  const dir = m[1];
  if (dir.includes("..") || /["']/.test(dir)) {
    return false;
  }
  const p = expandPath(dir);
  return !!p && GIT_C_DIRS.some((d) => isUnder(p, d));
}

// Returns true if this call needs owner trust.
export function needsOwner(toolName, toolInput) {
  if (SAFE_TOOLS.has(toolName)) {
    return false;
  }
  // AGENT-TEXT-AUDIT-0412: ALL Write/Edit/MultiEdit/NotebookEdit require owner trust
  // (blocks untrusted/room-context group writes, including memory/ & skills/).
  if (WRITE_TOOLS.has(toolName)) {
    return true;
  }
  if (toolName === "Bash") {
    const cmd = String(toolInput?.command ?? "").trim();
    if (!cmd || SHELL_META.test(cmd)) {
      return true;
    }
    if (/^git\s/.test(cmd) && GIT_OUTPUT_FLAG.test(cmd)) {
      return true;
    }
    if (SAFE_BASH.test(cmd) || isSafeGitC(cmd)) {
      return false;
    }
    return true;
  }
  if (toolName === "WebSearch") {
    return false;
  }
  if (toolName === "WebFetch") {
    return !isReadWebUrl(toolInput?.url);
  }
  return true; // other WebFetch, unknown MCP tools, anything new: fail-closed
}

export function ownerTrusted(state, now, ttlMin = DEFAULT_TTL_MIN) {
  if (!state || state.v !== 1) {
    return { ok: false, why: "trust marker missing/invalid" };
  }
  const o = state.last_owner_ts;
  const u = state.last_untrusted_ts;
  if (typeof o !== "number") {
    return { ok: false, why: "no owner message yet" };
  }
  if (typeof u === "number" && u >= o) {
    return { ok: false, why: `latest trigger is not owner (${state.last_reason})` };
  }
  if (now - o > ttlMin * 60_000) {
    return { ok: false, why: `owner trust expired (> ${ttlMin} min)` };
  }
  return { ok: true, why: state.last_reason };
}

export function decide(input, state, now, ttlMin) {
  const tool = input?.tool_name;
  if (typeof tool !== "string") {
    return { block: true, why: "malformed hook input" };
  }
  if (!needsOwner(tool, input.tool_input)) {
    return { block: false, why: "safe tool" };
  }
  const t = ownerTrusted(state, now, ttlMin);
  return t.ok ? { block: false, why: `owner: ${t.why}` } : { block: true, why: t.why };
}

function arg(name) {
  const i = process.argv.indexOf(name);
  return i > 0 ? process.argv[i + 1] : undefined;
}

function main() {
  let input = null;
  let state = null;
  try {
    input = JSON.parse(readFileSync(0, "utf8"));
  } catch {}
  const trustFile = arg("--trust-file");
  try {
    if (trustFile) {
      state = JSON.parse(readFileSync(trustFile, "utf8"));
    }
  } catch {}
  const ttl = Number(arg("--ttl-min") ?? DEFAULT_TTL_MIN);
  const d = decide(
    input,
    state,
    Date.now(),
    Number.isFinite(ttl) && ttl > 0 ? ttl : DEFAULT_TTL_MIN,
  );
  if (d.block) {
    process.stderr.write(
      `owner-gate: chặn ${input?.tool_name ?? "?"} — ${d.why}. ` +
        `Quyền ghi/mạng/VPS chỉ mở khi Hưng nhắn trực tiếp (DM, hoặc group không kèm room-context). ` +
        `Hãy trả lời bằng reply và xin Hưng nhắn lại; không tìm đường vòng.\n`,
    );
    process.exit(2);
  }
  process.exit(0);
}

if (import.meta.url === `file://${process.argv[1]}`) {
  main();
}
