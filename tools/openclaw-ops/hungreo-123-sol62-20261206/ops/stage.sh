#!/usr/bin/env bash
# Stage OpenClaw 2026.12.3 runtime + plugin tarballs into a NEW dir. Touches no profile, no service.
#   nohup setsid bash stage.sh > ~/openclaw-upgrade-20261206-123/stage.log 2>&1 < /dev/null &
set -Eeuo pipefail; umask 077
VER=2026.12.3
U=/home/hung/openclaw-upgrade-20261206-123
NODE_DIR=/home/hung/openclaw-node-24.22.1/node/bin
export PATH=$NODE_DIR:$PATH npm_config_cache=$U/npm-cache npm_config_registry=https://registry.npmjs.org
trap 'echo "STAGE_FAILED line $LINENO"' ERR
step() { printf '%s %s\n' "$(date +%T)" "$*"; }
mkdir -p -m 700 "$U/runtime" "$U/npm-cache"
step RUNTIME
[ -f "$U/runtime/package.json" ] || echo "{\"dependencies\":{\"openclaw\":\"$VER\"}}" > "$U/runtime/package.json"
(cd "$U/runtime" && npm install --save-exact --no-audit --no-fund "openclaw@$VER" 2>&1 | tail -8)
R=$U/runtime/node_modules/openclaw
echo "version: $(node "$R/dist/index.js" --version 2>&1 | tail -1)"
echo "engines: $(jq -c .engines "$R/package.json")  node: $(node --version)"
step PLUGINS_CACHE   # tarballs for offline plugins update inside the --network none container
for p in @openclaw/codex @openclaw/brave-plugin @openclaw/deepseek-provider @openclaw/parallel-plugin @openclaw/typesafe @openclaw/perplexity-plugin; do
  npm cache add "$p@$VER" >/dev/null 2>&1 && echo "cached $p@$VER" || echo "CACHE_FAIL $p@$VER"
done
npm cache add @martian-engineering/lossless-claw@1.3.0 >/dev/null 2>&1 && echo "cached lossless-claw@1.3.0"
step INSPECT
echo "-- openai manifest models:"
grep -ho 'gpt-6[.0-9]*-[a-z]*' "$R"/dist/extensions/openai/.setup/openclaw.plugin-*.mjs 2>/dev/null | sort | uniq -c || echo "  (manifest path not found)"
echo "-- any file mentioning gpt-6.2-sol under dist/extensions/openai:"
grep -rlo 'gpt-6\.2-sol' "$R/dist/extensions/openai" 2>/dev/null | sed "s|$R/||" | head -5 || true
echo "-- codex: $(jq -r '.version' "$U/runtime/node_modules/@openai/codex/package.json" 2>/dev/null || echo '?') ; deps: $(jq -c '.dependencies | with_entries(select(.key|test("codex")))' "$R/package.json")"
grep -rhoE 'CODEX_[A-Z_]*VERSION[^,;]{0,40}' "$R/dist" 2>/dev/null | sort -u | head -5 || true
echo "-- dist size: $(du -sh "$U/runtime" | cut -f1) cache: $(du -sh "$U/npm-cache" | cut -f1)"
step IMAGE
docker image inspect debian:bookworm-slim >/dev/null 2>&1 || docker pull -q debian:bookworm-slim
docker image inspect debian:bookworm-slim --format 'image {{.Id}}'
df -h / | tail -1
step STAGE_OK
