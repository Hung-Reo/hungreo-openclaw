#!/usr/bin/env bash
# Rùa: đổi primary openai/gpt-6.1-sol -> openai/gpt-6.2-sol trên core 12.3 (fallback GIỮ NGUYÊN). CẦN GO RIÊNG. Chưa chạy.
# Chỉ chạy SAU khi cutover-123.sh in UPGRADE_OK và Hưng UAT 12.3 xong.
#   cd ~/openclaw-upgrade-20261206-123 && nohup setsid bash ops/switch-sol62-123.sh > switch.out 2>&1 < /dev/null &
#   marker: SWITCH_OK | RESTORED | RESTORE_FAILED
# Port từ hungreo-117-sol62-20261123/switch-sol62.sh; thay chờ heartbeat cứng giờ bằng `profile-check idle`.
set -Eeuo pipefail
umask 077
export TZ=Asia/Ho_Chi_Minh
P=/home/hung/.openclaw-hungreo
U=/home/hung/openclaw-upgrade-20261206-123
NODE=/home/hung/openclaw-node-24.22.1/node/bin/node
ENTRY=$U/runtime/node_modules/openclaw/dist/index.js
UNIT=openclaw-gateway-hungreo.service
TIMER=openclaw-healthcheck.timer
DROP=/home/hung/.config/systemd/user/$UNIT.d/zzzzz-upgrade-99.conf
D=/home/hung/backups/hungreo-sol62-123-$(date +%Y%m%d-%H%M%S)
ready() { curl -sS --max-time 3 -o /dev/null -w '%{http_code}' http://127.0.0.1:18789/readyz 2>/dev/null; }
oc() (
  for item in $(compgen -v OPENCLAW_ || true); do unset "$item"; done
  unset TELEGRAM_BOT_TOKEN OPENAI_API_KEY
  set -a; source "$P/gateway.systemd.env"; set +a; unset OPENAI_API_KEY
  export OPENCLAW_PROFILE=hungreo OPENCLAW_STATE_DIR="$P" OPENCLAW_CONFIG_PATH="$P/openclaw.json" OPENCLAW_GATEWAY_PORT=18789 OPENCLAW_SYSTEMD_UNIT=$UNIT
  export PATH="${NODE%/*}:/usr/bin:/bin"
  if [[ "${OFFLINE:-1}" == 1 ]]; then export DBUS_SESSION_BUS_ADDRESS="unix:path=$U/missing-user-bus"; fi
  cd "$P/workspace"; timeout --kill-after=30 "${T:-300}" "$NODE" "$ENTRY" --profile hungreo "$@" </dev/null
)
start_back() {
  systemctl --user start "$UNIT"
  for i in $(seq 1 140); do [[ "$(ready)" == 200 ]] && break; sleep 3; done
  [[ "$(ready)" == 200 ]]
  systemctl --user start "$TIMER"
}
restore() {
  trap - ERR
  echo "RESTORE_BEGIN"
  systemctl --user stop "$UNIT" || true
  cp -p "$D/openclaw.json.pre-sol62" "$P/openclaw.json"
  if start_back; then echo "RESTORED readyz=$(ready) model=$(jq -r .agents.defaults.model.primary "$P/openclaw.json")"; else echo "RESTORE_FAILED backup=$D"; fi
  exit 1
}

# Preconditions: core 12.3 live, model 6.1, 6.2 in manifest, Rùa idle (no job due ≤ 20′, nothing running).
grep -q 'openclaw-upgrade-20261206-123' "$DROP"
grep -q 'OPENCLAW_SERVICE_VERSION=2026.12.3' "$DROP"
[[ "$(ready)" == 200 ]]
jq -e '.agents.defaults.model.primary == "openai/gpt-6.1-sol"' "$P/openclaw.json" >/dev/null
grep -rqF 'gpt-6.2-sol' "$U/runtime/node_modules/openclaw/dist/extensions/openai/openclaw.plugin.json"
python3 -I "$U/ops/profile-check.py" idle
mkdir -p -m 700 "$D"
echo "BACKUP_DIR=$D"
cp -p "$P/openclaw.json" "$D/openclaw.json.pre-sol62"
jq -c '.agents.defaults.model' "$P/openclaw.json" > "$D/model-before.json"
python3 -I "$U/ops/profile-check.py" batch "$P/openclaw.json" "$D/model-batch.json"

trap restore ERR
systemctl --user stop "$TIMER" openclaw-healthcheck.service
systemctl --user stop "$UNIT"
echo "$(date +%T) stopped"
oc config set --batch-file "$D/model-batch.json" --dry-run > "$D/dryrun.log" 2>&1
oc config set --batch-file "$D/model-batch.json" > "$D/set.log" 2>&1
oc config validate > "$D/validate.log" 2>&1
jq -e '.agents.defaults.model.primary == "openai/gpt-6.2-sol"' "$P/openclaw.json" >/dev/null
# fallback list must be untouched (hard rule 1: chỉ đổi primary theo GO)
[[ "$(jq -c '.agents.defaults.model.fallbacks' "$P/openclaw.json")" == "$(jq -c '.fallbacks' "$D/model-before.json")" ]]
python3 -I "$U/ops/profile-check.py" config "$D/openclaw.json.pre-sol62" updated
T_START=$(date '+%F %T')
start_back
echo "$(date +%T) readyz=$(ready)"
probe=$(cat /proc/sys/kernel/random/uuid)
OFFLINE=0 T=180 oc agent --agent main --session-id "$probe" --model openai/gpt-6.2-sol --thinking medium \
  --message 'Reply with exactly RUA_SOL62_OK. Do not use tools or send any messages.' --json --timeout 105 > "$D/receipt.json" 2> "$D/receipt.err"
python3 -I "$U/ops/profile-check.py" receipt "$D/receipt.json" gpt-6.2-sol RUA_SOL62_OK
COST_RE='fallbackUsed[":= ]+true|openrouter|api[-_ ]key'
LISTING_RE='\[gateway\] http server listening \([0-9]+ plugins: [a-z0-9, -]+; [0-9.]+s\)$'
cost=$(journalctl --user -u "$UNIT" --since "$T_START" --no-pager | grep -vE "$LISTING_RE" | grep -ciE "$COST_RE" || true)
[[ "$cost" == 0 ]]
echo "TIMER=$(systemctl --user is-active $TIMER) SUCKHOE=$(curl -s -o /dev/null -w %{http_code} http://127.0.0.1:18795/readyz)"
echo "SWITCH_OK backup=$D"
