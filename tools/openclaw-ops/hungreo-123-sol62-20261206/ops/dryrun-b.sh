#!/usr/bin/env bash
# Round B on the SAME migrated copy: codex plugin offline update from the prefetched cache + boot with the 12.3 preload.
#   nohup setsid bash ops/dryrun-b.sh > /home/hung/claude-dryrun-123-20261206/dryrun-b.log 2>&1 < /dev/null &
# Markers: DRYRUN_B_OK | DRYRUN_B_FAILED
set -Eeuo pipefail; umask 077
R=/home/hung/claude-dryrun-123-20261206; C=$R/profile; O=$R/out-b; OPS=$R/ops
trap 'echo "DRYRUN_B_FAILED line $LINENO"' ERR
step() { printf '%s %s\n' "$(date +%T)" "$*"; }
run() { "$OPS/docker-run.sh" "$@"; }
idx() { python3 -I -c "
import sqlite3,json
c=sqlite3.connect('file:$C/state/openclaw.sqlite?mode=ro',uri=True)
idx=json.loads(c.execute(\"select value_json from config_machine_state where state_key='plugins.installedIndex'\").fetchone()[0])['index']['installRecords']
print(' '.join(f'{k}={v.get(\"version\") or v.get(\"source\")}' for k,v in sorted(idx.items())))"; }
[ -d "$C" ]; mkdir -p -m 700 "$O"; ln -sfn "$O" "$R/out-b-link"
step BEFORE; idx
step CODEX_UPDATE
run run plugins update "@openclaw/codex@2026.12.3" --dry-run >"$O/codex.dryrun.log" 2>&1 || true
echo "  dry: $(grep -iE 'would|up to date|error' "$O/codex.dryrun.log" | head -1 | cut -c1-160)"
run run plugins update "@openclaw/codex@2026.12.3" >"$O/codex.update.log" 2>&1 || true
echo "  update: $(grep -o 'RC=[0-9]*' "$O/codex.update.log" | tail -1) $(grep -iE 'updated|error|failed' "$O/codex.update.log" | head -2 | cut -c1-200 | tr '\n' ' ')"
step AFTER; idx
for l in "$C"/npm/projects/openclaw-codex*/node_modules/openclaw; do [ -L "$l" ] && echo "  peer ${l#$C/npm/projects/} -> $(readlink "$l")"; done
ls -d "$C"/npm/projects/openclaw-codex*/node_modules/@openai/codex* 2>/dev/null | sed "s|$C/||"
step DOCTOR_RECHECK   # does Doctor still report codex unfinished?
run doctor >"$O/doctor2.log" 2>&1 || true
grep -o 'DOCTOR_RC=[0-9]* elapsed=[0-9]*s' "$O/doctor2.log"; grep -iE 'codex' "$O/doctor2.log" | cut -c1-200 | head -8 || true
step VALIDATE; run run config validate >"$O/config-validate.log" 2>&1 || true; grep -o 'RC=[0-9]*' "$O/config-validate.log" | tail -1
step BOOT_PRELOAD
run boot compat >"$O/boot-compat.out" 2>&1 || true; cat "$O/boot-compat.out"
g=$R/out/gateway-compat.log
echo "  preload marker: $(grep -c 'PLUGIN_BINDING_DECLINE_FALLBACK_IN_MEMORY 2026.12.3' "$g")"
grep -oE 'http server listening \([^)]*' "$g" | head -1 | cut -c1-300 || true
echo "  codex lines:"; grep -iE 'codex' "$g" | { grep -iE 'error|fail|warn|ready|start|version|app-server' || true; } | sed -E 's/[0-9]{9,}/<ID>/g' | cut -c1-220 | head -12
echo "  errors/warn (top):"; grep -iE 'error|fail|warn|deprecat' "$g" | { grep -v 'loadFailedCount=0' || true; } | sed -E 's/[0-9]{9,}/<ID>/g; s/^[^[]*//' | cut -c1-200 | sort | uniq -c | sort -rn | head -12
grep -iE '\bcodex\b' "$R/out/plugins-list-compat.txt" | head -4 | cut -c1-160 || true
cp -p "$g" "$O/gateway-compat-b.log"; cp -p "$R/out/plugins-list-compat.txt" "$O/" 2>/dev/null || true
du -sh "$R"; df -h / | tail -1
step DRYRUN_B_OK
