// ExecStartPre gate for the 12.3 runtime (replaces the 9.x sample-based patch test).
// Proves on the REAL staged dist: target chunk hash, exactly one decline/error branch, patched source parses,
// and the scoped command registry is present. Fails closed: systemd will not start the gateway.
import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { mkdtempSync, readFileSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import path from "node:path";
import test from "node:test";
import { fileURLToPath } from "node:url";
import { checkCommandRegistry } from "./command-registry-gate.mjs";

const here = path.dirname(fileURLToPath(import.meta.url));
const dist =
  process.env.OPENCLAW_DIST ||
  "/home/hung/openclaw-upgrade-20261206-123/runtime/node_modules/openclaw/dist";
const preload = readFileSync(path.join(here, "binding-compat.mjs"), "utf8");
const pick = (name) =>
  JSON.parse(preload.match(new RegExp(`const ${name} =\\s*("(?:[^"\\\\]|\\\\.)*")`))[1]);

void test("12.3 binding chunk matches the verified hash", () => {
  const digest = preload.match(/\|\| "([0-9a-f]{64})"/)[1];
  const src = readFileSync(path.join(dist, "dispatch-from-config-CUAme8AQ.mjs"), "utf8");
  assert.equal(createHash("sha256").update(src).digest("hex"), digest);
});

void test("exactly one decline/error branch and patched module parses", () => {
  const src = readFileSync(path.join(dist, "dispatch-from-config-CUAme8AQ.mjs"), "utf8");
  const from = pick("originalCases"),
    to = pick("preservedCases");
  assert.equal(src.split(from).length - 1, 1);
  const patched = src.replace(from, to);
  assert.match(patched, /falling through to OpenClaw agent processing`\);break;case`error`/);
  const file = path.join(mkdtempSync(path.join(tmpdir(), "oc123-")), "dispatch.mjs");
  writeFileSync(file, patched);
  const r = spawnSync(process.execPath, ["--check", file], { encoding: "utf8" });
  assert.equal(r.status, 0, r.stderr);
});

void test("scoped command registry present", () => {
  checkCommandRegistry(dist);
});
