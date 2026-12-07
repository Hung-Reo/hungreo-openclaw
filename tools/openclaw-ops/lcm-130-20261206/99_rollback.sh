#!/usr/bin/env bash
# 99 — Quay về lossless-claw 1.2.0. Chạy trên VPS trong ~/ops/lcm-130-20261206:
#   soft: bash 99_rollback.sh <bot> soft          cài lại 1.2.0, GIỮ lcm.db (1.3.0 chỉ thêm index/bảng; ASSUMPTION theo review, chưa thử)
#   hard: bash 99_rollback.sh <bot> hard <BACKUP_DIR> [force]
#         khôi phục openclaw.json + state/openclaw.sqlite + lcm.db + thư mục npm 1.2.0 từ backup của 10;
#         mất mọi thứ ghi sau lúc backup; trạng thái hiện tại được CẤT vào <BACKUP_DIR>/failed-*, không xoá.
# Core 11.x: plugins update offline-only → soft chạy update SAU khi stop.
set -euo pipefail
export TZ=Asia/Ho_Chi_Minh
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/lib.sh"
profile_vars "${1:-}"
MODE=${2:-}; B=${3:-}; FORCE=${4:-}
case "$MODE" in soft|hard) ;; *) echo "ABORT: mode = soft|hard"; exit 1 ;; esac
SPEC="$PKG@$FROM"
F=""
trap 'echo "FAILED ở dòng $LINENO — gateway $P có thể đang DỪNG, timer TẮT. ${F:+Trạng thái trước khôi phục nằm ở $F.}"' ERR

if [ "$MODE" = hard ]; then
  case "$B" in "$HOME"/backups/lcm-130-$P-*) ;; *) echo "ABORT: '$B' không phải backup lcm-130 của $P"; exit 1 ;; esac
  (cd "$B" && sha256sum -c --quiet SHA256SUMS) || { echo "ABORT: checksum backup sai — KHÔNG khôi phục"; exit 1; }
  echo "backup SHA256 OK"
  AGE_MIN=$(( ( $(date +%s) - $(stat -c %Y "$B/SHA256SUMS") ) / 60 ))
  if [ "$AGE_MIN" -gt 180 ] && [ "$FORCE" != force ]; then
    echo "ABORT: backup đã $AGE_MIN phút — hard sẽ mất dữ liệu ghi sau đó. Dùng soft, hoặc thêm 'force' nếu Hưng chấp nhận."; exit 1; fi
  DB=$(cat "$B/db_path"); RUNTIME=$(cat "$B/runtime_path")
  case "$DB" in "$D"/*) ;; *) echo "ABORT: db_path '$DB' không thuộc $D"; exit 1 ;; esac
  HC_WAS=$(cat "$B/healthcheck_timer_state")
  [ -f "$B/openclaw.json" ] && [ -f "$B/state/openclaw.sqlite" ] && [ -f "$B/lcm/$(basename "$DB")" ] && [ -f "$B/npm-lossless-$FROM.tgz" ] \
    || { echo "ABORT: thiếu file trong backup $B"; exit 1; }
else
  HC_WAS=active
fi

echo "== stop healthcheck + $P"
systemctl --user stop openclaw-healthcheck.timer openclaw-healthcheck.service || true
systemctl --user stop "$U" || true
sleep 5
[ "$(systemctl --user show "$U" -p MainPID --value)" = 0 ] || { echo "ABORT: $P chưa dừng"; exit 1; }

if [ "$MODE" = hard ]; then
  F="$B/failed-$(date +%Y%m%d-%H%M%S)"
  echo "== cất trạng thái hiện tại -> $F"
  mkdir -p -m 700 "$F/state" "$F/lcm" "$F/npm"
  cp -p "$D/openclaw.json" "$F/"
  for f in "$D/state/openclaw.sqlite"*; do [ ! -e "$f" ] || mv "$f" "$F/state/"; done
  for f in "$DB"*; do [ ! -e "$f" ] || mv "$f" "$F/lcm/"; done
  for d in "$D"/npm/projects/martian-engineering-lossless-claw-*; do [ ! -e "$d" ] || mv "$d" "$F/npm/"; done
  echo "== khôi phục từ $B"
  cp -p "$B/openclaw.json" "$D/openclaw.json"
  cp -p "$B"/state/* "$D/state/"
  cp -p "$B"/lcm/* "$(dirname "$DB")/"
  tar xzf "$B/npm-lossless-$FROM.tgz" -C "$D/npm/projects"
else
  S="$HOME/backups/lcm-130-$P-soft-$(date +%Y%m%d-%H%M%S)"
  mkdir -p -m 700 "$S/state"; cp -p "$D/openclaw.json" "$S/"
  for f in "$D/state/openclaw.sqlite" "$D/state/openclaw.sqlite-wal"; do [ ! -e "$f" ] || cp -p "$f" "$S/state/"; done
  echo "backup nhỏ trước soft: $S"
  DRY=$(oc_offline plugins update "$SPEC" --dry-run 2>&1 | redact_stream || true)
  echo "dry-run: $(grep -i would <<<"$DRY" | head -2 || true)"
  grep -q -- "-> $FROM" <<<"$DRY" || { echo "ABORT: dry-run không ra '-> $FROM' — gateway đang DỪNG, chạy hard hoặc start lại"; tail -15 <<<"$DRY"; exit 1; }
  oc_offline plugins update "$SPEC" 2>&1 | redact_stream | tail -10 || true
fi

read -r S_SPEC PTH < <(index_spec)
echo "index: $S_SPEC  package: $(jq -r .version "$PTH/package.json")"
[ "$(jq -r .version "$PTH/package.json")" = "$FROM" ] || { echo "ABORT: package không phải $FROM"; exit 1; }
[ "$S_SPEC" = "$SPEC" ] || { echo "ABORT: index không phải $SPEC"; exit 1; }
NM=$(dirname "$(dirname "$PTH")")
[ "$(jq -r .version "$NM/openclaw/package.json" 2>/dev/null || echo none)" = "$CORE" ] || ln -sfn "$RUNTIME" "$NM/openclaw"
[ "$(systemctl --user show "$U" -p MainPID --value)" = 0 ] || { echo "ABORT: gateway tự chạy lại"; exit 1; }

echo "== start $P"
SINCE=$(date '+%F %T'); systemctl --user start "$U"
wait_ready "$SINCE" 96 || { echo "STOP: $P không ready — timer vẫn TẮT"; journalctl --user -u "$U" --since "$SINCE" --no-pager | grep -iE 'error|fail' | redact_stream | tail -10 || true; exit 1; }
READYZ=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/readyz")
echo "readyz: $READYZ"
[ "$READYZ" = 200 ] || { echo "STOP: readyz=$READYZ — timer vẫn TẮT"; exit 1; }
[ "$HC_WAS" = active ] && systemctl --user start openclaw-healthcheck.timer || true
echo "healthcheck.timer: $(systemctl --user is-active openclaw-healthcheck.timer || true)"
echo "OK 99 $MODE $P"
