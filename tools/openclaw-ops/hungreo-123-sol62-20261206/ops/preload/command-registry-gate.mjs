// 12.3 gate: the scoped plugin command registry (upstream fix behind verify-command-registry-98) must still be present.
// 12.3 dist is minified and chunk names changed, so search content across dist instead of fixed file names.
import { readdirSync, readFileSync } from "node:fs";
import path from "node:path";

export function checkCommandRegistry(dist) {
  const all = readdirSync(dist)
    .filter((f) => f.endsWith(".mjs"))
    .map((f) => readFileSync(path.join(dist, f), "utf8"));
  const has = (s) => all.some((t) => t.includes(s));
  const missing = [
    ["no restorePluginCommands", !has("restorePluginCommands(")],
    ["activatePluginRegistry(t,s.cacheKey", has("activatePluginRegistry(t,s.cacheKey")],
    ["activatePluginRegistry(v,s.cacheKey", has("activatePluginRegistry(v,s.cacheKey")],
    [
      "r?.registry??requireActivePluginRegistry()",
      has("r?.registry??requireActivePluginRegistry()"),
    ],
    ["return e.commands.map(", has("return e.commands.map(")],
    [
      "listRegisteredPluginCommands(requireActivePluginRegistry())",
      has("listRegisteredPluginCommands(requireActivePluginRegistry())"),
    ],
    ["const e=getPluginRegistryForContext();", has("const e=getPluginRegistryForContext();")],
  ]
    .filter(([, ok]) => !ok)
    .map(([n]) => n);
  if (missing.length) {
    throw new Error(
      "Expected scoped OpenClaw 12.3 command registry; missing: " + missing.join(", "),
    );
  }
}
