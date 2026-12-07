#!/usr/bin/env bash
# Hưng GO 06/12 21:31 "GO cutover 22:35" (run 1, rolled back); GO 07/12 05:14 "A" + 05:17 "làm ngay" (run 2, gate hẹp). Chạy bởi timer systemd --user (hungreo-cutover-123), không phụ thuộc Mac.
# Disk guard + chờ Rùa idle (heartbeat 22:33 chạy xong) tối đa tới 22:55, rồi mới gọi cutover-123.sh apply.
set -uo pipefail
U=/home/hung/openclaw-upgrade-20261206-123
cd "$U"
exec >>"$U/cutover.out" 2>&1
export PATH=/usr/bin:/bin TZ=Asia/Ho_Chi_Minh
echo "LAUNCH $(date -Iseconds)"
free_gb=$(df -BG --output=avail /home | tail -1 | tr -dc 0-9)
if ((free_gb < 15)); then echo "ABORT_DISK free=${free_gb}G < 15G (chưa dừng gì)"; exit 1; fi
echo "disk_free=${free_gb}G"
deadline=$(date -d '2026-12-07 05:40:00' +%s)
until python3 -I ops/profile-check.py idle; do
  if (( $(date +%s) >= deadline )); then echo "ABORT_NOT_IDLE $(date +%T) (chưa dừng gì)"; exit 1; fi
  sleep 20
done
exec bash ops/cutover-123.sh apply
