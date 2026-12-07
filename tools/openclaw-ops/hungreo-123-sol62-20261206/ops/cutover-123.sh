#!/usr/bin/env bash
# Rùa (hungreo) OpenClaw 2026.11.7 -> 2026.12.3, KEEP model openai/gpt-6.1-sol. CẦN GO RIÊNG CỦA HƯNG. Chưa chạy.
# Port từ hungreo-117-sol62-20261123/cutover.sh (bản đã PASS 24/11) + dry-run 06/12 (README, ISSUE-LOG H123-*).
#   cd ~/openclaw-upgrade-20261206-123 && nohup setsid bash ops/cutover-123.sh apply > cutover.out 2>&1 < /dev/null &
#   theo dõi: grep -E 'UPGRADE_OK|CUTOVER_FAILED|ROLLBACK_FAILED|ROLLED_BACK' cutover.out ; cat <backup>/phase   (không pgrep -f)
#   rollback tay: bash ops/cutover-123.sh rollback <BACKUP_DIR>
# Không đổi model (đổi sang 6.2 = ops/switch-sol62-123.sh, GO riêng). Không đụng Suckhoe (kiểm PID/NRestarts không đổi).
set -Eeuo pipefail
umask 077
export TZ=Asia/Ho_Chi_Minh

UPGRADE=/home/hung/openclaw-upgrade-20261206-123
OLD_UPGRADE=/home/hung/openclaw-upgrade-hungreo-20261123-117
OLD="$OLD_UPGRADE/runtime"
RUNTIME="$UPGRADE/runtime"
NODE=/home/hung/openclaw-node-24.22.1/node/bin/node
ENTRY="$RUNTIME/node_modules/openclaw/dist/index.js"
OLD_ENTRY="$OLD/node_modules/openclaw/dist/index.js"
PROFILE=/home/hung/.openclaw-hungreo
OPS="$UPGRADE/ops"
PRELOAD="$OPS/preload/binding-compat.mjs"
PRELOAD_TEST="$OPS/preload/preload-123.test.mjs"
OLD_TEST=/home/hung/openclaw-upgrade-20261003/live-gates/patch-openclaw-plugin-binding-decline-fallback.test.mjs
UNIT=openclaw-gateway-hungreo.service
PEER_UNIT=openclaw-gateway-suckhoe.service
TIMER=openclaw-healthcheck.timer
TIMER_WORKER=openclaw-healthcheck.service
FINANCE=hungreo-finance-backup.service
UNITS=/home/hung/.config/systemd/user
DROP="$UNITS/$UNIT.d/zzzzz-upgrade-99.conf"
HOLD="$UNITS/$UNIT.d/zzzzzz-hungreo-123-maintenance.conf"
FINANCE_DROP="$UNITS/$FINANCE.d/zz-upgrade-99.conf"
WRAPPER=/home/hung/bin/openclaw
BACKUP_ROOT=/home/hung/backups/hungreo-rollback-openclaw-123
MIN_FREE_GB=15
export PATH="${NODE%/*}:/usr/bin:/bin"

check() { python3 "$OPS/profile-check.py" "$@"; }
unit() { systemctl --user "$@"; }
ready() { curl -sS --max-time 3 -o /dev/null -w '%{http_code}' "http://127.0.0.1:$1/readyz" 2>/dev/null; }
pid() { unit show "$1" -p MainPID --value; }
listener() { ss -H -ltn "sport = :$1" | grep -q .; }

wait_ready() {
  local expect=$1 running i
  for ((i=0; i<140; i++)); do   # ≤ 420 s: 12.3 boot ~70–80 s + LCM/plugin init
    running=$(pid "$UNIT")
    if [[ "$running" != 0 && "$(ready 18789 || true)" == 200 ]] &&
       grep -zFxq -- "$expect" "/proc/$running/cmdline" 2>/dev/null; then
      return 0
    fi
    sleep 3
  done
  echo "Rùa chưa ready với runtime dự kiến"
  return 1
}

wait_stopped() {
  [[ "$(pid "$UNIT")" == 0 ]] && ! listener 18789 && ! listener 8787
}

atomic_copy() {
  local source=$1 destination=$2 temp
  temp=$(mktemp "${destination}.123.XXXXXXXX")
  cp -p -- "$source" "$temp"
  mv -fT -- "$temp" "$destination"
}

phase() {
  echo "$1" > "$B/phase.tmp"
  mv -fT "$B/phase.tmp" "$B/phase"
  sync -f "$B"
  printf '%s %s\n' "$(date -Iseconds)" "$1"
}

restore_timer() {
  if [[ "$(cat "$B/timer-state")" == active ]]; then
    unit start "$TIMER" && unit is-active --quiet "$TIMER"
  fi
}

start_old_gateway() {
  unit start --no-block "$UNIT" &&
    wait_ready "$OLD_ENTRY" &&
    restore_timer
}

rollback() {
  trap - ERR INT TERM HUP
  if [[ "$(cat "$B/phase")" == ROLLED_BACK ]]; then
    wait_ready "$OLD_ENTRY" && restore_timer
    return $?
  fi
  local post
  echo "ROLLBACK_BEGIN backup=$B"
  unit stop "$TIMER" "$TIMER_WORKER" || return 1
  unit stop "$UNIT" || return 1
  wait_stopped || return 1
  if [[ "$(cat "$B/phase")" == STOP_BACKUP && ! -e "$B/profile" && -d "$PROFILE" ]]; then
    start_old_gateway || return 1
    phase ROLLED_BACK
    echo "ROLLED_BACK backup=$B"
    return
  fi
  if [[ -d "$B/profile" ]]; then
    (cd "$B/profile" && sha256sum -c --quiet "$B/critical.sha256") || return 1
    if [[ -e "$PROFILE" ]]; then
      post=$(mktemp -d "$B/post-cutover.XXXXXXXX") || return 1
      mv -T "$PROFILE" "$post/profile" || return 1
      echo "POST_CUTOVER_PRESERVED $post/profile"
    fi
    mv -T "$B/profile" "$PROFILE" || return 1
  fi
  [[ -f "$PROFILE/openclaw.json" ]] || return 1
  atomic_copy "$B/old-gateway.conf" "$DROP" || return 1
  atomic_copy "$B/old-finance.conf" "$FINANCE_DROP" || return 1
  atomic_copy "$B/old-cli" "$WRAPPER" || return 1
  if [[ -f "$HOLD" ]]; then
    post=$(mktemp "$B/maintenance.XXXXXXXX.conf") || return 1
    mv -T "$HOLD" "$post" || return 1
  fi
  unit daemon-reload || return 1
  start_old_gateway || return 1
  phase ROLLED_BACK
  echo "ROLLED_BACK backup=$B"
}

failed() {
  local rc=$1 line=$2
  if ((BASH_SUBSHELL > 0)); then exit "$rc"; fi
  trap - ERR INT TERM HUP
  echo "CUTOVER_FAILED rc=$rc line=$line phase=$(cat "$B/phase")"
  case "$(cat "$B/phase")" in
    PRECHECK|PRECOPY) echo "Rùa vẫn trên 11.7, chưa dừng." ;;
    SUCCESS) echo "Đã xong trước lỗi này." ;;
    OPEN_TRAFFIC) echo "TRAFFIC_MAY_HAVE_RUN — vẫn rollback để về 11.7; trạng thái 12.3 được giữ ở post-cutover.*"; rollback || echo "ROLLBACK_FAILED backup=$B" ;;
    *) rollback || echo "ROLLBACK_FAILED backup=$B" ;;
  esac
  exit "$rc"
}

oc() (
  local item
  for item in $(compgen -v OPENCLAW_ || true); do unset "$item"; done
  unset TELEGRAM_BOT_TOKEN OPENAI_API_KEY
  set -a
  source "$PROFILE/gateway.systemd.env"
  set +a
  unset OPENAI_API_KEY
  export OPENCLAW_PROFILE=hungreo OPENCLAW_STATE_DIR="$PROFILE"
  export OPENCLAW_CONFIG_PATH="$PROFILE/openclaw.json" OPENCLAW_GATEWAY_PORT=18789
  export OPENCLAW_SYSTEMD_UNIT="$UNIT"
  export OPENCLAW_SKIP_CHANNELS=1 OPENCLAW_SKIP_CRON=1
  export npm_config_cache="$UPGRADE/npm-cache" npm_config_registry=https://registry.npmjs.org
  export PATH="$RUNTIME/node_modules/.bin:${NODE%/*}:/usr/bin:/bin"
  if [[ "${OC_OFFLINE_SERVICE:-1}" == 1 ]]; then
    export DBUS_SESSION_BUS_ADDRESS="unix:path=$UPGRADE/missing-user-bus"
  fi
  cd "$PROFILE/workspace"
  timeout --kill-after=45 "${OC_TIMEOUT_SECONDS:-220}" "$NODE" "$ENTRY" --profile hungreo "$@" </dev/null
)

verify_peer() {
  [[ "$(pid "$PEER_UNIT")" == "$(cat "$B/peer-pid")" ]]
  [[ "$(unit show "$PEER_UNIT" -p NRestarts --value)" == "$(cat "$B/peer-restarts")" ]]
  [[ "$(ready 18795)" == 200 ]]
}

capture_units() {
  cp -a "$UNITS/$UNIT" "$UNITS/$UNIT.d" "$UNITS/$FINANCE" "$UNITS/$FINANCE.d" "$B/"
  cp -p "$DROP" "$B/old-gateway.conf"
  cp -p "$FINANCE_DROP" "$B/old-finance.conf"
  cp -p "$WRAPPER" "$B/old-cli"
}

build_dispatch() {
  python3 - "$B" "$UPGRADE" "$OLD_UPGRADE" "$OLD_TEST" "$PRELOAD" "$PRELOAD_TEST" <<'PY'
from pathlib import Path
import sys
b, stage, old = map(Path, sys.argv[1:4])
old_test, preload, preload_test = sys.argv[4:7]
current = (b / "old-gateway.conf").read_text()
old_rt, new_rt = str(old / "runtime"), str(stage / "runtime")
old_pre = str(old / "ops/binding-compat.mjs")
assert current.count(old_rt) == 3, "expected 3 refs to the 11.7 runtime (ExecStart + PATH x2)"
assert current.count(old_pre) == 1 and current.count(old_test) == 1 and "OPENCLAW_SERVICE_VERSION=2026.11.7" in current
new = current.replace(old_pre, preload).replace(old_rt, new_rt).replace(old_test, preload_test).replace("2026.11.7", "2026.12.3")
assert str(old) not in new and new.count(preload) == 1 and new.count(preload_test) == 1 and "OPENCLAW_SERVICE_VERSION=2026.12.3" in new
(b / "new-gateway.conf").write_text(new)
finance = (b / "old-finance.conf").read_text()
assert finance.count(old_rt) == 1 and "finance backup" in finance
(b / "new-finance.conf").write_text(finance.replace(old_rt, new_rt))
wrapper = (b / "old-cli").read_text()
anchor = "  if [[ \"$selected\" == hungreo ]] && grep -q 'openclaw-upgrade-hungreo-20261123-117' \"$dropin\" 2>/dev/null; then"
assert wrapper.count(anchor) == 1
wrapper = wrapper.replace(anchor, (
    "  if [[ \"$selected\" == hungreo ]] && grep -q 'openclaw-upgrade-20261206-123' \"$dropin\" 2>/dev/null; then\n"
    f"    entry={new_rt}/node_modules/openclaw/dist/index.js\n"
    + anchor.replace("  if ", "  elif ", 1)
))
(b / "new-cli").write_text(wrapper)
for dest, source in [("new-gateway.conf", "old-gateway.conf"), ("new-finance.conf", "old-finance.conf"), ("new-cli", "old-cli")]:
    (b / dest).chmod((b / source).stat().st_mode & 0o777)
PY
  bash -n "$B/new-cli"
}

# Run 1 (06/12 22:51) tripped on the startup plugin list only: 12.3 preloads the openrouter provider plugin
# (allowed+enabled, key in env). Ignore exactly that listing line; any other openrouter/api-key/fallback line still counts.
COST_RE='fallbackUsed[":= ]+true|openrouter|api[-_ ]key'
LISTING_RE='\[gateway\] http server listening \([0-9]+ plugins: [a-z0-9, -]+; [0-9.]+s\)$'
cost_filter() { grep -vE "$LISTING_RE" | grep -ciE "$COST_RE" || true; }
journal_cost_lines() {
  journalctl --user -u "$UNIT" --since "$1" --no-pager | cost_filter
}

# ---------------- main ----------------
[[ "$(hostname -s)" == srv1367812 ]]
[[ -x "$NODE" ]]
exec 9>"$UPGRADE/hungreo-123.lock"
flock -n 9
if [[ "${1:-}" == rollback ]]; then
  B=$(realpath -e -- "${2:?Specify the backup directory}")
  [[ "$B" == "$BACKUP_ROOT/"* && -f "$B/phase" ]]
  rollback
  exit
fi
[[ "${1:-}" == apply ]]
[[ -d "$PROFILE" && ! -L "$PROFILE" ]]
[[ ! -e "$HOLD" && "$(ready 18789)" == 200 && "$(ready 18795)" == 200 ]]
[[ "$(unit is-active "$TIMER")" == active ]]
[[ "$(unit is-active "$FINANCE" || true)" == inactive ]]
grep -q 'openclaw-upgrade-hungreo-20261123-117' "$DROP"
jq -e '.agents.defaults.model.primary == "openai/gpt-6.1-sol"' "$PROFILE/openclaw.json" >/dev/null
free_gb=$(df -BG --output=avail /home | tail -1 | tr -dc 0-9)
((free_gb >= MIN_FREE_GB)) || { echo "ABORT disk ${free_gb}G < ${MIN_FREE_GB}G"; exit 1; }
"$NODE" --test "$PRELOAD_TEST" >/dev/null
"$NODE" --import "$PRELOAD" "$ENTRY" --version | grep -Fq "2026.12.3"
[[ "$(jq -r .version "$UPGRADE/prefetch-codex/node_modules/@openai/codex/package.json")" == 0.172.0 ]]
mkdir -p -m 700 "$BACKUP_ROOT"
B=$(mktemp -d "$BACKUP_ROOT/$(date +%Y%m%d-%H%M%S).XXXXXXXX")
echo "BACKUP_DIR=$B"
phase PRECHECK
trap 'failed $? $LINENO' ERR
trap 'failed 130 $LINENO' INT TERM HUP
capture_units
build_dispatch
unit is-active "$TIMER" > "$B/timer-state"
pid "$PEER_UNIT" > "$B/peer-pid"
unit show "$PEER_UNIT" -p NRestarts --value > "$B/peer-restarts"
[[ "$(stat -c %d "$PROFILE")" == "$(stat -c %d "$B")" ]]
required=$(du -sB1 "$PROFILE" | cut -f1)
free=$(df -B1 --output=avail "$B" | tail -1)
((free > required + 5 * 1024 * 1024 * 1024))
check idle
check writer-scan-access

phase PRECOPY
working="$B/working"
mkdir -m 700 "$working"
rsync -aHAX --numeric-ids --delete --exclude='*-shm' "$PROFILE/" "$working/" >"$B/precopy.log" 2>&1 || [[ $? == 24 ]]
check idle
[[ "$(unit is-active "$FINANCE" || true)" == inactive ]]

phase STOP_BACKUP
T_STOP=$(date +%s); echo "$T_STOP" > "$B/t-stop"
unit stop "$TIMER" "$TIMER_WORKER"
unit stop "$UNIT"
wait_stopped
check writers
rsync -aHAXc --numeric-ids --delete --exclude='*-shm' "$PROFILE/" "$working/" >"$B/cold-copy.log" 2>&1
rsync -aHAXcn --numeric-ids --delete --exclude='*-shm' --itemize-changes "$PROFILE/" "$working/" >"$B/copy-compare.log" 2>&1
[[ ! -s "$B/copy-compare.log" ]]
check db "$working"
check writers
(cd "$PROFILE" && for f in openclaw.json gateway.systemd.env state/openclaw.sqlite agents/main/agent/openclaw-agent.sqlite lcm.db; do
  sha256sum "$f"
  if [[ -f "$f-wal" ]]; then sha256sum "$f-wal"; fi
done) > "$B/critical.sha256"
sha256sum "$B/old-gateway.conf" "$B/old-finance.conf" "$B/old-cli" > "$B/unit-cli.sha256"
sync -f "$B"

phase SWAP
mv -T "$PROFILE" "$B/profile"
mv -T "$working" "$PROFILE"
# must-keep from the frozen 11.7 original (gateway stopped, nothing runs)
mkdir -m 700 "$B/before"
cp -p "$B/profile/openclaw.json" "$B/before/"
python3 -I "$OPS/compare.py" snapshot "$B/profile" "$B/before/must-keep.json"

phase MIGRATE
atomic_copy "$B/new-gateway.conf" "$DROP"
# Doctor có thể tự restart gateway (lesson 24/11): HOLD channels+cron trước, dừng lại sau Doctor.
printf '[Service]\nEnvironment=OPENCLAW_SKIP_CHANNELS=1 OPENCLAW_SKIP_CRON=1\n' >"$HOLD"
unit daemon-reload
OC_TIMEOUT_SECONDS=600 oc doctor --fix --non-interactive --no-workspace-suggestions >"$B/doctor-fix.log" 2>&1
if [[ "$(pid "$UNIT")" != 0 ]]; then
  echo "doctor_restarted_gateway=yes, stopping again"
  unit stop "$UNIT"
fi
wait_stopped
python3 -I "$OPS/compare.py" compare "$B/before" "$PROFILE" "$RUNTIME/node_modules/openclaw/skills" | tee "$B/compare-doctor.txt"

plugins=(
  @openclaw/codex@2026.12.3
  @openclaw/brave-plugin@2026.12.3
  @openclaw/deepseek-provider@2026.12.3
  @openclaw/parallel-plugin@2026.12.3
  @openclaw/typesafe@2026.12.3
  @openclaw/perplexity-plugin@2026.12.3
)
phase PLUGINS
for spec in "${plugins[@]}"; do
  label=${spec#@openclaw/}
  oc plugins update "$spec" --dry-run > "$B/$label.dryrun.log" 2>&1
  grep -Fq '2026.12.3' "$B/$label.dryrun.log"
done
for spec in "${plugins[@]}"; do
  label=${spec#@openclaw/}
  if grep -Fq "is up to date (2026.12.3)" "$B/$label.dryrun.log"; then
    echo "$label already 2026.12.3, update skipped"
    continue
  fi
  oc plugins update "$spec" > "$B/$label.update.log" 2>&1
done
"$NODE" "$OPS/peer-links.mjs" "$PROFILE" "$RUNTIME/node_modules/openclaw"
oc config validate >"$B/config-validate.log" 2>&1
python3 -I "$OPS/compare.py" compare "$B/before" "$PROFILE" "$RUNTIME/node_modules/openclaw/skills" | tee "$B/compare-plugins.txt"
check db "$PROFILE"
for attempt in 1 2 3; do
  if oc models auth list --json >"$B/auth.json" 2>"$B/auth.err"; then break; fi
  ((attempt < 3)) && sleep 20
done
python3 "$OPS/verify-auth.py" "$B/auth.json"

phase START_RESTRICTED
atomic_copy "$B/new-finance.conf" "$FINANCE_DROP"
atomic_copy "$B/new-cli" "$WRAPPER"
unit daemon-reload
T_START=$(date '+%F %T')
unit start "$UNIT"
wait_ready "$ENTRY"
! listener 8787
verify_peer
journalctl --user -u "$UNIT" --since "$T_START" --no-pager | grep -Fq 'PLUGIN_BINDING_DECLINE_FALLBACK_IN_MEMORY 2026.12.3'
journalctl --user -u "$UNIT" --since "$T_START" --no-pager | grep -oE 'http server listening \([^)]*' | head -1 | tee "$B/plugins-loaded.txt"
for p in codex lossless-claw hungreo-finance openai telegram; do grep -q "$p" "$B/plugins-loaded.txt"; done
"$WRAPPER" --profile hungreo --version | grep -Fq '2026.12.3'
"$WRAPPER" --profile suckhoe --version | grep -Fq '2026.9.36'

phase MODEL_CHECK
probe_id=$(cat /proc/sys/kernel/random/uuid)
oc agent --agent main --session-id "$probe_id" --model openai/gpt-6.1-sol --thinking medium \
  --message 'Reply with exactly RUA_SOL61_OK. Do not use tools or send any messages.' --json --timeout 105 \
  >"$B/sol61-receipt.json" 2>"$B/sol61-receipt.err"
check receipt "$B/sol61-receipt.json" gpt-6.1-sol RUA_SOL61_OK
[[ "$(journal_cost_lines "$T_START")" == 0 ]]

phase OPEN_TRAFFIC
unit stop "$UNIT"
wait_stopped
mv -T "$HOLD" "$B/maintenance-used.conf"
unit daemon-reload
T_OPEN=$(date '+%F %T')
unit start "$UNIT"
wait_ready "$ENTRY"
for ((i=0; i<40; i++)); do
  listener 8787 && break
  sleep 2
done
listener 8787
verify_peer
oc channels status --probe --json > "$B/channels-status.json" 2>"$B/channels-status.err"
python3 "$OPS/verify-channel.py" "$B/channels-status.json"
[[ "$(journal_cost_lines "$T_OPEN")" == 0 ]]
restore_timer
phase SUCCESS
echo "downtime_s=$(( $(date +%s) - T_STOP ))"
echo "UPGRADE_OK backup=$B"
