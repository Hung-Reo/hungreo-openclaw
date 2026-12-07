// 12.3 port of the 11.7 preload (hungreo-117-sol62-20261123/binding-compat.mjs).
// Why: when a bound plugin DECLINES an inbound message, upstream (still in 12.3) replies with the "declined" text and stops.
// Hungreo wants the decline to fall through to normal agent processing; "error" keeps the upstream terminal reply.
// Patched in memory only, on the exact verified chunk; any mismatch throws so the gateway refuses to start.
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { registerHooks } from "node:module";
import path from "node:path";
import { pathToFileURL } from "node:url";
import { checkCommandRegistry } from "./command-registry-gate.mjs";

const VERSION = "2026.12.3";
const dist = path.dirname(path.resolve(process.argv[1]));
const target = path.join(dist, "dispatch-from-config-CUAme8AQ.mjs");
const digest =
  process.env.HUNGREO_BINDING_DIGEST_123 ||
  "3930605a86be907394b77907abd8622b63ec1e36e4c32d0ac1aa4ac1fcb8b54b";
const original = readFileSync(target, "utf8");
if (createHash("sha256").update(original).digest("hex") !== digest) {
  throw new Error(`Unexpected OpenClaw ${VERSION} binding implementation`);
}
const originalCases =
  "case`declined`:case`error`:{const e=await h();if(l.status===`error`)logVerbose(`plugin-bound inbound claim failed for ${g.pluginId}: ${l.error}`);await v({text:l.status===`error`?buildPluginBindingErrorText(g):buildPluginBindingDeclinedText(g)},`terminal`,e);return await finishPluginBindingDispatch(l.status)}";
const preservedCases =
  "case`declined`:logVerbose(`plugin-bound inbound declined by ${g.pluginId}; falling through to OpenClaw agent processing`);break;case`error`:{const e=await h();logVerbose(`plugin-bound inbound claim failed for ${g.pluginId}: ${l.error}`);await v({text:buildPluginBindingErrorText(g)},`terminal`,e);return await finishPluginBindingDispatch(l.status)}";
const offset = original.indexOf(originalCases);
if (offset === -1 || offset !== original.lastIndexOf(originalCases)) {
  throw new Error(`Expected exactly one ${VERSION} binding decline/error branch`);
}
const patched = original.replace(originalCases, preservedCases);
const targetUrl = pathToFileURL(target).href;
checkCommandRegistry(dist);
registerHooks({
  load(url, context, nextLoad) {
    const result = nextLoad(url, context);
    if (url !== targetUrl) {
      return result;
    }
    const source =
      typeof result.source === "string"
        ? result.source
        : Buffer.from(result.source ?? "").toString("utf8");
    if (source !== original) {
      throw new Error(`OpenClaw ${VERSION} binding source changed after validation`);
    }
    process.stderr.write(`PLUGIN_BINDING_DECLINE_FALLBACK_IN_MEMORY ${VERSION}\n`);
    return { ...result, source: patched };
  },
});
