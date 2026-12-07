#!/usr/bin/env bash
# Isolated runner for the 12.3 dry-run copy. ALWAYS --network none (copy holds real OAuth; no refresh possible).
R=/home/hung/claude-dryrun-123-20261206
U=/home/hung/openclaw-upgrade-20261206-123
U117=/home/hung/openclaw-upgrade-hungreo-20261123-117
exec docker run --rm --network none --user 1001:1001 --memory 3g --cpus 1.5 --pids-limit 768 \
  -v $R/chome:/home/hung -v $R/ctmp:/tmp -v $R/profile:/home/hung/.openclaw-hungreo \
  -v $U/runtime:$U/runtime:ro -v $U/npm-cache:$U/npm-cache \
  -v $U117/ops:$U117/ops:ro -v $U/ops:$U/ops:ro \
  -v /home/hung/openclaw-node-24.22.1:/home/hung/openclaw-node-24.22.1:ro \
  -v $R/ops:/home/hung/ops:ro -v $R/out:/home/hung/out \
  -e NODE_OPTIONS=--max-old-space-size=2048 -e HOME=/home/hung -e TZ=Asia/Ho_Chi_Minh --name claude-dryrun-123 \
  debian:bookworm-slim bash /home/hung/ops/inner.sh "$@"
