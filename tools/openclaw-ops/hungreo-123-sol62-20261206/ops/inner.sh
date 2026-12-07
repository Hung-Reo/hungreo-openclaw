#!/usr/bin/env bash
# Runs inside the isolated container (no network). Commands: version | doctor | run <args…> | boot
set -uo pipefail
P=/home/hung/.openclaw-hungreo
U=/home/hung/openclaw-upgrade-20261206-123
U117=/home/hung/openclaw-upgrade-hungreo-20261123-117
NODE=/home/hung/openclaw-node-24.22.1/node/bin/node
ENTRY=$U/runtime/node_modules/openclaw/dist/index.js
for item in $(compgen -v OPENCLAW_ || true); do unset "$item"; done
set -a; source "$P/gateway.systemd.env"; set +a
unset TELEGRAM_BOT_TOKEN OPENAI_API_KEY OPENROUTER_API_KEY DEEPSEEK_API_KEY
export OPENCLAW_PROFILE=hungreo OPENCLAW_STATE_DIR="$P" OPENCLAW_CONFIG_PATH="$P/openclaw.json" OPENCLAW_GATEWAY_PORT=18789
export OPENCLAW_SYSTEMD_UNIT=openclaw-gateway-hungreo.service OPENCLAW_SKIP_CHANNELS=1 OPENCLAW_SKIP_CRON=1 OPENCLAW_SERVICE_VERSION=2026.12.3
export npm_config_cache="$U/npm-cache" npm_config_registry=https://registry.npmjs.org npm_config_offline=true
export PATH="$U/runtime/node_modules/.bin:${NODE%/*}:/usr/bin:/bin"
export DBUS_SESSION_BUS_ADDRESS="unix:path=/nonexistent-bus"
cd "$P/workspace"
oc() { timeout --kill-after=45 "${T:-600}" "$NODE" "$ENTRY" --profile hungreo "$@" </dev/null; }
ready() { "$NODE" -e 'fetch("http://127.0.0.1:18789/readyz").then(r=>process.exit(r.status==200?0:1),()=>process.exit(1))'; }
case "$1" in
  version) oc --version ;;
  doctor) start=$(date +%s); oc doctor --fix --non-interactive --no-workspace-suggestions; rc=$?; echo "DOCTOR_RC=$rc elapsed=$(( $(date +%s)-start ))s" ;;
  run) shift; T=${T:-300} oc "$@"; echo "RC=$?" ;;
  boot)
    pre=(); [ "${2:-compat}" = compat ] && pre=(--import "${PRELOAD:-$U/ops/preload/binding-compat.mjs}")
    start=$(date +%s)
    "$NODE" "${pre[@]}" "$ENTRY" gateway --port 18789 > /home/hung/out/gateway-${2:-compat}.log 2>&1 &
    gw=$!
    ok=0; for i in $(seq 1 100); do kill -0 $gw 2>/dev/null || break; ready && { ok=1; break; }; sleep 3; done
    echo "BOOT_${2:-compat} ready=$ok after=$(( $(date +%s)-start ))s alive=$(kill -0 $gw 2>/dev/null && echo 1 || echo 0)"
    [ $ok = 1 ] && sleep 20   # let background LCM/plugin init log
    T=120 oc plugins list > /home/hung/out/plugins-list-${2:-compat}.txt 2>&1; echo "PLUGINS_LIST_RC=$?"
    kill $gw 2>/dev/null; wait $gw 2>/dev/null; echo "GW_STOPPED" ;;
esac
exit 0
