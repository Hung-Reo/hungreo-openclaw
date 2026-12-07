#!/usr/bin/env bash
# 10 — Nâng lossless-claw 1.2.0 → 1.3.0 cho MỘT profile. Chạy TRÊN VPS, tách khỏi ssh:
#   cd ~/ops/lcm-130-20261206 && nohup setsid bash 10_upgrade.sh suckhoe > ~/ops/lcm-130-20261206/10_suckhoe.log 2>&1 < /dev/null &
#   theo dõi: grep -E 'OK 10|FAILED|ABORT|ROLLED_BACK|ROLLBACK_FAILED' ~/ops/lcm-130-20261206/10_suckhoe.log   (không dùng pgrep -f)
# Stop-first. Thứ tự: điều kiện (+ dry-run nếu core 9.x) → tắt healthcheck → stop → (dry-run nếu core 11.x, offline-only)
#   → backup khi đã dừng → plugins update đúng spec → kiểm index/package/plugin khác/config/gateway vẫn dừng → relink peer
#   → start → chờ ready (≤ 480s, 1.3.0 dựng index lần đầu) → readyz + LCM → bật lại healthcheck.
# Lỗi SAU khi update đã chạm đĩa: tự chạy 99_rollback.sh hard (AUTO_ROLLBACK=0 để tắt).
# Không đụng: model/auth/fallback/slots, core, plugin khác, Hermes. Không in secret/chatId/nội dung chat.
set -euo pipefail
export TZ=Asia/Ho_Chi_Minh
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh"

profile_vars "${1:-}"
if [ "$P" = hungreo ] && [ "${ALLOW_HUNGREO:-0}" != 1 ]; then
  echo "ABORT: hungreo chỉ chạy sau khi Suckhoe soak + Hưng GO riêng (ALLOW_HUNGREO=1). Core 11.7: đường offline chưa chạy thật lần nào."; exit 1
fi
SPEC="$PKG@$TO"
B="$HOME/backups/lcm-130-$P-$(date +%Y%m%d-%H%M%S)"
PHASE=precheck
T_STOP=""

on_err() {
  local line=$1
  trap - ERR
  echo "FAILED ở dòng $line (phase=$PHASE)"
  case "$PHASE" in
    precheck) echo "Chưa đổi gì, gateway $P vẫn chạy." ;;
    stop|dryrun|backup)
      echo "Plugin CHƯA đổi → bật lại $P + healthcheck timer như cũ."
      systemctl --user start "$U" || true
      [ "${HC_WAS:-active}" = active ] && systemctl --user start openclaw-healthcheck.timer || true
      echo "  $P=$(systemctl --user is-active "$U" || true) timer=$(systemctl --user is-active openclaw-healthcheck.timer || true)" ;;
    *)
      if [ "${AUTO_ROLLBACK:-1}" = 1 ] && [ -f "$B/SHA256SUMS" ]; then
        echo "== AUTO ROLLBACK hard từ $B"
        if bash "$HERE/99_rollback.sh" "$P" hard "$B"; then echo "ROLLED_BACK $P"; else echo "ROLLBACK_FAILED $P — gateway có thể đang DỪNG, timer TẮT"; fi
      else
        echo "Gateway $P có thể đang DỪNG/lỗi, timer TẮT. Chạy: bash $HERE/99_rollback.sh $P hard $B"
      fi ;;
  esac
}
trap 'on_err $LINENO' ERR

stopped() { [ "$(systemctl --user show "$U" -p MainPID --value)" = 0 ] && ! ss -ltn "sport = :$PORT" | grep -q LISTEN; }

echo "== [0] điều kiện $P ($(date '+%F %T')) core=$CORE offline_only=$OFFLINE_ONLY"
[ "$(systemctl --user is-active "$U")" = active ] || { echo "ABORT: $U không active"; exit 1; }
[ -n "$RUNTIME" ] && [ "$CORE" != unknown ] || { echo "ABORT: không đọc được runtime/core từ ExecStart"; exit 1; }
read -r CUR_SPEC CUR_PATH < <(index_spec)
echo "  index: $CUR_SPEC"
[ "$CUR_SPEC" = "$PKG@$FROM" ] || { echo "ABORT: spec hiện tại không phải $FROM"; exit 1; }
[ "$(jq -r .version "$CUR_PATH/package.json")" = "$FROM" ] || { echo "ABORT: package tại installPath không phải $FROM"; exit 1; }
[ -f "$DB" ] || { echo "ABORT: không thấy $DB"; exit 1; }
DB_G=$(( $(du -BG "$DB" | cut -f1 | tr -dc 0-9) ))
FREE=$(df -BG --output=avail / | tail -1 | tr -dc 0-9)
[ "$FREE" -ge $((3 + 2*DB_G)) ] || { echo "ABORT: disk trống ${FREE}G < 3G + 2×db"; exit 1; }
[ ! -e "$B" ] || { echo "ABORT: $B đã tồn tại"; exit 1; }
DUE=$(jobs_due 20); echo "$DUE"
grep -q "due_in_20m=0 " <<<"$DUE" || { echo "ABORT: có job đến hạn trong 20 phút"; exit 1; }
dry_run() {
  if [ "$OFFLINE_ONLY" = 1 ]; then DRY=$(oc_offline plugins update "$SPEC" --dry-run 2>&1 | redact_stream || true)
  else DRY=$(oc_profile plugins update "$SPEC" --dry-run 2>&1 | redact_stream || true); fi
  echo "  dry-run: $(grep -iE 'would|refus|offline' <<<"$DRY" | head -3 | tr '\n' ' ')"
  grep -q "$FROM -> $TO" <<<"$DRY" || { echo "ABORT: dry-run không ra '$FROM -> $TO':"; tail -15 <<<"$DRY"; false; }
}
[ "$OFFLINE_ONLY" = 1 ] || dry_run
CFG_HASH0=$(sha256sum "$D/openclaw.json" | cut -c1-12)
OTHER0=$(other_plugins)
IDX0=$(lcm_stats | grep '  indexes:')
echo "  config=$CFG_HASH0 db=$(du -h "$DB" | cut -f1) disk_free=${FREE}G runtime=$RUNTIME"

PHASE=stop
echo "== [1] tắt healthcheck timer + stop $P"
HC_WAS=$(systemctl --user is-active openclaw-healthcheck.timer || true)
systemctl --user stop openclaw-healthcheck.timer openclaw-healthcheck.service || true
T_STOP=$(date +%s)
systemctl --user stop "$U"
sleep 5
stopped || { echo "ABORT: $P chưa dừng / cổng còn mở"; false; }
echo "  $P stopped $(date '+%T') (healthcheck timer trước đó: $HC_WAS)"

if [ "$OFFLINE_ONLY" = 1 ]; then
  PHASE=dryrun
  echo "== [1b] dry-run offline (core $CORE)"
  dry_run
  sleep 10; stopped || { echo "ABORT: gateway tự chạy lại sau dry-run"; systemctl --user stop "$U" || true; false; }
fi

PHASE=backup
echo "== [2] backup -> $B (không chép -shm)"
QC=$(python3 - "$DB" "$D/state/openclaw.sqlite" <<'PY'
import sqlite3,sys
for p in sys.argv[1:3]:
    r=sqlite3.connect("file:"+p+"?mode=ro",uri=True).execute("pragma quick_check").fetchone()[0]
    if r!="ok": print(f"FAIL:{p}:{r}"); sys.exit(0)
print("ok")
PY
)
echo "  lcm + state quick_check: $QC"
[ "$QC" = ok ] || { echo "ABORT: quick_check=$QC"; false; }
mkdir -p -m 700 "$B/state" "$B/lcm"
cp -p "$D/openclaw.json" "$B/"
for f in "$D/state/openclaw.sqlite" "$D/state/openclaw.sqlite-wal"; do [ ! -e "$f" ] || cp -p "$f" "$B/state/"; done
for f in "$DB" "$DB-wal"; do [ ! -e "$f" ] || cp -p "$f" "$B/lcm/"; done
tar czf "$B/npm-lossless-$FROM.tgz" -C "$D/npm/projects" $(cd "$D/npm/projects" && ls -d martian-engineering-lossless-claw-*)
echo "$HC_WAS" > "$B/healthcheck_timer_state"
echo "$DB" > "$B/db_path"
echo "$RUNTIME" > "$B/runtime_path"
echo "$OTHER0" > "$B/other_plugins.json"
(cd "$B" && find . -type f ! -name SHA256SUMS -exec sha256sum {} \; | sort -k2 > SHA256SUMS)
(cd "$B" && sha256sum -c --quiet SHA256SUMS) || { echo "ABORT: checksum backup sai"; false; }
du -sh "$B"

PHASE=update
echo "== [3] plugins update $SPEC"
if [ "$OFFLINE_ONLY" = 1 ]; then OCU=oc_offline; else OCU=oc_profile; fi
UPD=$($OCU plugins update "$SPEC" 2>&1) || { redact_stream <<<"$UPD" | tail -15; echo "ABORT: plugins update lỗi"; false; }
redact_stream <<<"$UPD" | tail -10
read -r NEW_SPEC NEW_PATH < <(index_spec)
echo "  index: $NEW_SPEC"
[ "$NEW_SPEC" = "$SPEC" ] || { echo "ABORT: index không phải $SPEC"; false; }
[ "$(jq -r .version "$NEW_PATH/package.json")" = "$TO" ] || { echo "ABORT: package mới không phải $TO"; false; }
[ "$(other_plugins)" = "$OTHER0" ] || { echo "ABORT: plugin khác bị đổi"; diff <(echo "$OTHER0" | jq -S .) <(other_plugins | jq -S .) | head -20; false; }
echo "  plugin khác: không đổi"
sleep 10; stopped || { echo "ABORT: gateway tự chạy lại sau plugins update"; false; }
NM=$(dirname "$(dirname "$NEW_PATH")")
if [ "$(jq -r .version "$NM/openclaw/package.json" 2>/dev/null || echo none)" != "$CORE" ]; then
  ln -sfn "$RUNTIME" "$NM/openclaw"; echo "  relink peer openclaw -> $RUNTIME"
else
  echo "  peer openclaw OK ($(readlink -f "$NM/openclaw"))"
fi
echo "  config hash: $CFG_HASH0 -> $(sha256sum "$D/openclaw.json" | cut -c1-12)"
python3 - "$D/openclaw.json" "$B/openclaw.json" <<'PY'
import json,sys
def flat(d,p=""):
    o={}
    if isinstance(d,dict):
        for k,v in d.items(): o.update(flat(v,p+"."+k))
    else: o[p]=d
    return o
a=flat(json.load(open(sys.argv[1]))); b=flat(json.load(open(sys.argv[2])))
ks=[k for k in sorted(set(a)|set(b)) if a.get(k)!=b.get(k)]
sens=lambda k:any(x in k.lower() for x in("token","key","secret","password"))
print("  config changed keys:",len(ks))
for k in ks: print("   ",k,"| old=","<R>" if sens(k) else b.get(k),"| new=","<R>" if sens(k) else a.get(k))
bad=[k for k in ks if any(x in k for x in(".model",".auth","fallback",".slots",".providers",".channels"))]
if bad: print("ABORT: đổi khoá cấm:",bad); sys.exit(1)
PY

PHASE=start
echo "== [4] start $P"
SINCE=$(date '+%F %T')
systemctl --user start "$U"
wait_ready "$SINCE" 96 || { echo "ABORT: $P không ready sau 480s"; journalctl --user -u "$U" --since "$SINCE" --no-pager | grep -iE 'error|lossless|lcm|fail' | redact_stream | cut -c1-220 | tail -15 || true; false; }
READYZ=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/readyz")
echo "  readyz: $READYZ  downtime≈$(( $(date +%s) - T_STOP ))s"
[ "$READYZ" = 200 ] || { echo "ABORT: readyz=$READYZ"; false; }
LOG=$(journalctl --user -u "$U" --since "$SINCE" --no-pager)
grep -oE 'http server listening \([0-9]+ plugins: [^)]*' <<<"$LOG" | head -1 | cut -c1-220 || true
grep -oE 'http server listening \([0-9]+ plugins: [^)]*' <<<"$LOG" | grep -q 'lossless-claw' || { echo "ABORT: lossless-claw không có trong danh sách plugin khởi động"; false; }
echo "  log lossless/lcm lỗi/cảnh báo:"; grep -iE 'lossless|\[lcm\]|migration' <<<"$LOG" | grep -iE 'error|fail|warn' | redact_stream | cut -c1-220 | tail -8 || true
FB=$(grep -ciE 'fallbackUsed[":= ]+true|openrouter|api[-_ ]key' <<<"$LOG" || true); echo "  fallback/openrouter/api-key lines: $FB"
ST=$(lcm_stats); echo "$ST"
grep -q 'lcm quick_check: ok' <<<"$ST" || { echo "ABORT: lcm quick_check sau start != ok"; false; }
echo "  index trước: ${IDX0#*indexes: }"
[ "$IDX0" = "$(grep '  indexes:' <<<"$ST")" ] && echo "  index 1.3.0: CHƯA thấy mới (có thể dựng ở lượt mở DB đầu tiên)" || echo "  index 1.3.0: ĐÃ đổi"

PHASE=done
trap - ERR
[ "$HC_WAS" = active ] && systemctl --user start openclaw-healthcheck.timer || true
echo "  healthcheck.timer: $(systemctl --user is-active openclaw-healthcheck.timer || true)"
echo "  $P $(systemctl --user is-active "$U") pid=$(systemctl --user show "$U" -p MainPID --value) start=$SINCE"
echo "BACKUP=$B"
echo "OK 10 $P"
