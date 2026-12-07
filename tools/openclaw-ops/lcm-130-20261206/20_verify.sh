#!/usr/bin/env bash
# 20 — READ-ONLY verify sau 10_upgrade.sh (chạy lại được khi soak):  bash 20_verify.sh suckhoe
set -u
export TZ=Asia/Ho_Chi_Minh
. "$(dirname "$0")/lib.sh"
profile_vars "${1:?bot}" || exit 1
SINCE=$(systemctl --user show "$U" -p ActiveEnterTimestamp --value | awk '{print $2" "$3}')
PID=$(systemctl --user show "$U" -p MainPID --value)
echo "== $P $(systemctl --user is-active "$U") pid=$PID since=$SINCE NRestarts=$(systemctl --user show "$U" -p NRestarts --value) readyz=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/readyz") now=$(date '+%F %T')"
echo "core=$CORE env_ver=$(strings /proc/$PID/environ | grep ^OPENCLAW_SERVICE_VERSION= | cut -d= -f2) rss_MiB=$(( $(awk '/VmRSS/{print $2}' /proc/$PID/status)/1024 )) swap_MiB=$(( $(awk '/VmSwap/{print $2}' /proc/$PID/status)/1024 ))"
echo "healthcheck.timer=$(systemctl --user is-active openclaw-healthcheck.timer)"
jq -c '{primary:.agents.defaults.model.primary,fb:.agents.defaults.model.fallbacks,slot:.plugins.slots.contextEngine,lcm:.plugins.entries["lossless-claw"].config}' "$D/openclaw.json"
read -r S PTH < <(index_spec)
NM=$(dirname "$(dirname "$PTH")")
echo "index: $S package=$(jq -r .version "$PTH/package.json") peer=$( [ -L "$NM/openclaw" ] && echo symlink || echo NOT-symlink) -> $(readlink -f "$NM/openclaw") ($(jq -r .version "$NM/openclaw/package.json" 2>/dev/null))"
[ -L "$NM/openclaw" ] || ls -la "$NM/openclaw" | head -5
echo "npm projects lossless: $(cd "$D/npm/projects" && ls -d martian-engineering-lossless-claw-* | tr '\n' ' ')"
echo "other plugins sha: $(other_plugins | sha256sum | cut -c1-12)"
lcm_stats
python3 - "$DB" <<'PY'
import sqlite3,sys
c=sqlite3.connect("file:"+sys.argv[1]+"?mode=ro",uri=True)
print("  tables (grant/delegat/migration):",[r[0] for r in c.execute("select name from sqlite_master where type='table' and (name like '%grant%' or name like '%delegat%' or name like '%migration%')")])
try: print("  lcm_migration_state:",c.execute("select * from lcm_migration_state").fetchall()[:10])
except Exception as e: print("  lcm_migration_state:",e)
PY
J=$(journalctl --user -u "$U" --since "$SINCE" --no-pager)
echo "-- log từ lúc start: lỗi/cảnh báo (bỏ rss_threshold)"
grep -iE 'error|fail|warn|unhandled' <<<"$J" | grep -v rss_threshold | redact_stream | cut -c1-220 | tail -10 || true
echo "-- LCM log: $(grep -ciE 'lossless|\[lcm\]' <<<"$J") dòng; lỗi=$(grep -iE 'lossless|\[lcm\]' <<<"$J" | grep -ciE 'error|fail' || true); repair/ordinal/index/migrat:"
grep -iE 'lossless|\[lcm\]' <<<"$J" | grep -iE 'repair|ordinal|index|migrat|grant' | redact_stream | cut -c1-200 | tail -6 || true
LL=/tmp/openclaw/lossless-claw-$(date +%F).log
[ -f "$LL" ] && echo "-- $LL: lỗi=$(grep -ciE 'error|fail' "$LL") repair/index=$(grep -ciE 'repair|ordinal|index' "$LL")" || true
echo "-- fallback/openrouter/api-key từ lúc start: $(grep -ciE 'fallbackUsed[":= ]+true|openrouter|api[-_ ]key' <<<"$J" || true)"
echo "-- lượt Telegram: inbound=$(grep -c 'Inbound message' <<<"$J" || true) outbound_ok=$(grep -c 'outbound send ok' <<<"$J" || true)"
echo "-- model-fetch theo giờ từ lúc start:"; model_fetch_hourly "$SINCE" | sed 's/^/  /'
echo "   model-fetch tổng từ lúc start: $(grep -c 'model-fetch' <<<"$J" || true)"
codex_quota
jobs_due 60
free -m | sed -n 2,3p
