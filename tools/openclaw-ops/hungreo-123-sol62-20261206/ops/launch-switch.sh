#!/usr/bin/env bash
# Hưng GO 07/12 05:47 "go đổi sol 6.2". Timer systemd --user (hungreo-switch-sol62), chờ khe idle (job 06:00/06:04/06:33) tới 06:39.
set -uo pipefail
U=/home/hung/openclaw-upgrade-20261206-123
cd "$U"
exec >>"$U/switch.out" 2>&1
export PATH=/usr/bin:/bin TZ=Asia/Ho_Chi_Minh
echo "LAUNCH $(date -Iseconds)"
deadline=$(date -d '2026-12-07 06:39:00' +%s)
until python3 -I ops/profile-check.py idle 2>/dev/null; do
  if (( $(date +%s) >= deadline )); then echo "ABORT_NOT_IDLE $(date +%T) (chưa đổi gì)"; exit 1; fi
  sleep 15
done
echo "idle_at=$(date +%T)"
exec bash ops/switch-sol62-123.sh
