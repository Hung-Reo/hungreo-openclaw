#!/usr/bin/env bash
# 00 — READ-ONLY. Kiểm trước khi nâng lossless-claw 1.2.0 → 1.3.0.  Chạy:  bash 00_precheck.sh [suckhoe hungreo]
# Không stop/restart, không ghi config/state. Dry-run `plugins update` chỉ chạy khi core cho phép online (9.x);
# core 11.x từ chối khi gateway đang chạy → dry-run dời vào 10_upgrade.sh, ngay sau stop.
set -u
export TZ=Asia/Ho_Chi_Minh
. "$(dirname "$0")/lib.sh"

echo "== now $(date '+%F %T')"
free -m | sed -n 2,3p
df -h / | tail -1
for p in ${*:-suckhoe hungreo}; do
  profile_vars "$p" || exit 1
  PID=$(systemctl --user show "$U" -p MainPID --value)
  echo; echo "################ $P (:$PORT)"
  echo "gateway=$(systemctl --user is-active "$U") pid=$PID since=$(systemctl --user show "$U" -p ActiveEnterTimestamp --value) NRestarts=$(systemctl --user show "$U" -p NRestarts --value) readyz=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/readyz")"
  echo "core(runtime)=$CORE env_ver=$(strings /proc/$PID/environ 2>/dev/null | grep ^OPENCLAW_SERVICE_VERSION= | cut -d= -f2) offline_only=$OFFLINE_ONLY"
  echo "runtime=$RUNTIME"
  echo "-- config LCM / model (chỉ đọc)"
  jq -c '{slot:.plugins.slots.contextEngine, lcm:.plugins.entries["lossless-claw"].config, primary:.agents.defaults.model.primary, fb:.agents.defaults.model.fallbacks}' "$D/openclaw.json"
  read -r CUR_SPEC CUR_PATH < <(index_spec)
  echo "-- index: $CUR_SPEC  package=$(jq -r .version "$CUR_PATH/package.json" 2>/dev/null)"
  NM=$(dirname "$(dirname "$CUR_PATH")")
  echo "   peer openclaw -> $(readlink -f "$NM/openclaw" 2>/dev/null) ($(jq -r .version "$NM/openclaw/package.json" 2>/dev/null))"
  echo "-- other plugins: $(other_plugins | cut -c1-400)"
  echo "-- lcm.db $(du -h "$DB" | cut -f1) (+wal $(du -h "$DB-wal" 2>/dev/null | cut -f1))"
  lcm_stats
  echo "-- cron"
  jobs_due 30
  echo "-- model-fetch theo giờ (12h qua)"
  model_fetch_hourly "-12h" | sed 's/^/  /'
  codex_quota
  echo "-- fallback/openrouter/api-key 24h: $(journalctl --user -u "$U" --since -24h --no-pager | grep -ciE 'fallbackUsed[":= ]+true|openrouter|api[-_ ]key' || true)"
  if [ "$OFFLINE_ONLY" = 0 ]; then
    echo "-- DRY-RUN plugins update $PKG@$TO"
    H0=$(sha256sum "$D/openclaw.json" | cut -c1-12); O0=$(other_plugins | sha256sum | cut -c1-12)
    DRY=$(oc_profile plugins update "$PKG@$TO" --dry-run 2>&1 | redact_stream || true)
    echo "$DRY" | tail -6 | sed 's/^/  /'
    H1=$(sha256sum "$D/openclaw.json" | cut -c1-12); O1=$(other_plugins | sha256sum | cut -c1-12)
    echo "  config_hash $H0 -> $H1 ; other_plugins $O0 -> $O1 ; package now $(jq -r .version "$CUR_PATH/package.json")"
    grep -q "$FROM -> $TO" <<<"$DRY" && echo "  DRYRUN_PASS" || echo "  DRYRUN_FAIL"
  else
    echo "-- DRY-RUN: bỏ qua (core $CORE offline-only) — 10_upgrade.sh chạy dry-run sau khi stop"
  fi
done
echo; echo "== backup lcm-130 hiện có"; ls -d "$HOME"/backups/lcm-130-* 2>/dev/null || echo "  (chưa có)"
echo "OK 00"
