import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, writeFileSync } from "node:fs";
import { tmpdir, homedir } from "node:os";
import { join } from "node:path";
// Run: node --test owner-gate/owner-gate.test.mjs
import test from "node:test";
import { decide, needsOwner, ownerTrusted } from "./owner-gate.mjs";

const NOW = 1_800_000_000_000;
const H = homedir();
const owner = {
  v: 1,
  last_owner_ts: NOW - 60_000,
  last_untrusted_ts: null,
  last_reason: "owner_dm",
};
const hermesAfter = {
  v: 1,
  last_owner_ts: NOW - 120_000,
  last_untrusted_ts: NOW - 60_000,
  last_reason: "sender_is_bot",
};
const groupWithRoomCtx = {
  v: 1,
  last_owner_ts: NOW - 120_000,
  last_untrusted_ts: NOW - 60_000,
  last_reason: "owner_group_with_room_context",
};

void test("safe tools never need owner", () => {
  for (const t of [
    "Read",
    "Grep",
    "Glob",
    "mcp__plugin_telegram_telegram__reply",
    "mcp__plugin_telegram_telegram__download_attachment",
  ]) {
    assert.equal(needsOwner(t, {}), false, t);
  }
});

void test("writes: all Write/Edit/MultiEdit/NotebookEdit require owner (blocks room-context & untrusted, allows DM owner)", () => {
  assert.equal(needsOwner("Write", { file_path: `${H}/collab-bot/memory/a.md` }), true);
  assert.equal(needsOwner("Edit", { file_path: "~/collab-bot/.claude/skills/x/SKILL.md" }), true);
  assert.equal(
    needsOwner("Edit", { file_path: `${H}/collab-bot/work/hungreo-openclaw/src/a.ts` }),
    true,
  );
  assert.equal(needsOwner("Write", { file_path: `${H}/collab-bot/memory/../work/x` }), true);
  assert.equal(needsOwner("Write", { file_path: `${H}/collab-bot/memoryX/a` }), true);
  assert.equal(needsOwner("Write", {}), true);

  // Group with room-context must block both Write and Edit even under memory/ or skills/
  assert.equal(
    decide(
      { tool_name: "Write", tool_input: { file_path: `${H}/collab-bot/memory/a.md` } },
      groupWithRoomCtx,
      NOW,
    ).block,
    true,
  );
  assert.equal(
    decide(
      { tool_name: "Edit", tool_input: { file_path: `${H}/collab-bot/memory/MEMORY.md` } },
      groupWithRoomCtx,
      NOW,
    ).block,
    true,
  );
  assert.equal(
    decide(
      {
        tool_name: "Write",
        tool_input: { file_path: `${H}/collab-bot/.claude/skills/x/SKILL.md` },
      },
      groupWithRoomCtx,
      NOW,
    ).block,
    true,
  );
  assert.equal(
    decide(
      { tool_name: "Edit", tool_input: { file_path: `${H}/collab-bot/.claude/skills/x/SKILL.md` } },
      groupWithRoomCtx,
      NOW,
    ).block,
    true,
  );

  // Trusted DM owner still succeeds
  assert.equal(
    decide(
      { tool_name: "Write", tool_input: { file_path: `${H}/collab-bot/memory/a.md` } },
      owner,
      NOW,
    ).block,
    false,
  );
  assert.equal(
    decide(
      { tool_name: "Edit", tool_input: { file_path: `${H}/collab-bot/.claude/skills/x/SKILL.md` } },
      owner,
      NOW,
    ).block,
    false,
  );
});

void test("bash: tiny read-only allowlist without metachars", () => {
  assert.equal(needsOwner("Bash", { command: "git status" }), false);
  assert.equal(needsOwner("Bash", { command: "ls -la /tmp" }), false);
  assert.equal(needsOwner("Bash", { command: "git status; curl x" }), true);
  assert.equal(needsOwner("Bash", { command: "cat a | nc host 1" }), true);
  assert.equal(needsOwner("Bash", { command: "ls $(whoami)" }), true);
  assert.equal(needsOwner("Bash", { command: "git push" }), true);
  assert.equal(needsOwner("Bash", { command: "npm install" }), true);
  assert.equal(needsOwner("Bash", { command: "lsof -i" }), true);
});

void test("network / unknown tools are owner-only", () => {
  for (const t of ["WebFetch", "mcp__some__new_tool", "FutureTool"]) {
    assert.equal(needsOwner(t, {}), true, t);
  }
});

// CLAUDE-BOT-READ-20261201
void test("read web: WebSearch free, WebFetch only https exact allowlisted host", () => {
  assert.equal(needsOwner("WebSearch", { query: "x" }), false);
  assert.equal(
    needsOwner("WebFetch", {
      url: "https://raw.githubusercontent.com/Hung-Reo/third-eye/b5acd07/docs/x.md",
    }),
    false,
  );
  assert.equal(needsOwner("WebFetch", { url: "https://GitHub.com/a" }), false);
  for (const url of [
    "https://evil.com/",
    "http://github.com/",
    "https://github.com.evil.com/",
    "https://user@github.com/",
    "https://u:p@github.com/",
    "https://github.com:8443/",
    "https://evilgithub.com/",
    "not a url",
    "",
    undefined,
  ]) {
    assert.equal(needsOwner("WebFetch", { url }), true, String(url));
  }
});

void test("git -C reads only inside ~/repos or ~/collab-bot; --output always owner", () => {
  assert.equal(
    needsOwner("Bash", { command: "git -C ~/repos/third-eye show b5acd07:docs/x.md" }),
    false,
  );
  assert.equal(needsOwner("Bash", { command: `git -C ${H}/collab-bot log -5` }), false);
  assert.equal(
    needsOwner("Bash", { command: "git -C /home/claudebot/repos/third-eye diff HEAD~1" }),
    false,
  );
  for (const command of [
    "git -C ~/repos/../.ssh log",
    "git -C /etc log",
    "git -C ~/reposX log",
    "git -C ~/repos push",
    "git diff --output=/tmp/x",
    "git -C ~/repos/a show --output=x",
    "git log --output /tmp/y",
    'git -C "~/repos" log',
    "curl https://github.com",
    "rm x",
  ]) {
    assert.equal(needsOwner("Bash", { command }), true, command);
  }
});

void test("decide: untrusted + WebFetch evil.com blocks, allowlisted passes", () => {
  assert.equal(
    decide({ tool_name: "WebFetch", tool_input: { url: "https://evil.com" } }, hermesAfter, NOW)
      .block,
    true,
  );
  assert.equal(
    decide({ tool_name: "WebFetch", tool_input: { url: "https://github.com/x" } }, hermesAfter, NOW)
      .block,
    false,
  );
  assert.equal(decide({ tool_name: "WebSearch", tool_input: {} }, null, NOW).block, false);
});

void test("trust state rules", () => {
  assert.equal(ownerTrusted(owner, NOW).ok, true);
  assert.equal(ownerTrusted(hermesAfter, NOW).ok, false);
  assert.equal(ownerTrusted(null, NOW).ok, false);
  assert.equal(ownerTrusted({ v: 2 }, NOW).ok, false);
  assert.equal(ownerTrusted({ ...owner, last_owner_ts: NOW - 121 * 60_000 }, NOW).ok, false);
  assert.equal(ownerTrusted({ ...owner, last_untrusted_ts: owner.last_owner_ts }, NOW).ok, false); // tie -> closed
});

void test("decide: malformed input blocks", () => {
  assert.equal(decide(null, owner, NOW).block, true);
  assert.equal(
    decide({ tool_name: "Bash", tool_input: { command: "npm i" } }, hermesAfter, NOW).block,
    true,
  );
  assert.equal(
    decide({ tool_name: "Bash", tool_input: { command: "npm i" } }, owner, NOW).block,
    false,
  );
  assert.equal(decide({ tool_name: "Read", tool_input: {} }, null, NOW).block, false);
});

void test("CLI: exit codes end-to-end (fail-closed when trust file missing)", () => {
  const dir = mkdtempSync(join(tmpdir(), "owner-gate-"));
  const tf = join(dir, "trust.json");
  const run = (input, file) =>
    spawnSync(
      process.execPath,
      [new URL("./owner-gate.mjs", import.meta.url).pathname, "--trust-file", file],
      { input: JSON.stringify(input), encoding: "utf8" },
    );
  const web = { tool_name: "WebFetch", tool_input: { url: "https://x" } };
  assert.equal(run(web, join(dir, "missing.json")).status, 2);
  writeFileSync(tf, JSON.stringify({ ...owner, last_owner_ts: Date.now() - 1000 }));
  assert.equal(run(web, tf).status, 0);
  writeFileSync(
    tf,
    JSON.stringify({
      ...owner,
      last_owner_ts: Date.now() - 2000,
      last_untrusted_ts: Date.now() - 1000,
    }),
  );
  const r = run(web, tf);
  assert.equal(r.status, 2);
  assert.match(r.stderr, /owner-gate: chặn WebFetch/);
  writeFileSync(tf, "{not json");
  assert.equal(run(web, tf).status, 2);
  assert.equal(run({ tool_name: "Read", tool_input: {} }, tf).status, 0);
});
