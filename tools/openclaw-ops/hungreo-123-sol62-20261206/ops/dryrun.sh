#!/usr/bin/env bash
# Offline dry-run 11.7 -> 12.3 for hungreo on a COPY. Never stops/edits the live profile.
#   nohup setsid bash ops/dryrun.sh > /home/hung/claude-dryrun-123-20261206/dryrun.log 2>&1 < /dev/null &
# Markers: DRYRUN_OK | DRYRUN_FAILED
set -Eeuo pipefail; umask 077
P=/home/hung/.openclaw-hungreo
U=/home/hung/openclaw-upgrade-20261206-123
U117=/home/hung/openclaw-upgrade-hungreo-20261123-117
R=/home/hung/claude-dryrun-123-20261206; C=$R/profile; O=$R/out; OPS=$R/ops
trap 'echo "DRYRUN_FAILED line $LINENO"' ERR
step() { printf '%s %s\n' "$(date +%T)" "$*"; }
run() { "$OPS/docker-run.sh" "$@"; }
schema() { python3 -I - "$1" <<'PY'
import sqlite3,sys,glob,os
p=sys.argv[1]
for f in [p+"/state/openclaw.sqlite"]+sorted(glob.glob(p+"/agents/*/agent/openclaw-agent.sqlite"))+[p+"/lcm.db"]:
    if not os.path.exists(f): continue
    c=sqlite3.connect("file:"+f+"?mode=ro",uri=True)
    uv=c.execute("pragma user_version").fetchone()[0]
    t=[r[0] for r in c.execute("select name from sqlite_master where type='table' and (name like '%schema%' or name like '%migration%')")]
    extra=""
    for tb in t:
        try:
            row=c.execute('select * from "%s" order by rowid desc limit 1' % tb).fetchone()
            extra+=" %s=%s" % (tb,row)
        except Exception: pass
    nt=c.execute("select count(*) from sqlite_master where type='table'").fetchone()[0]
    print("  %s user_version=%s tables=%s%s" % (f.replace(p,""),uv,nt,extra[:300]))
PY
}
[[ ! -e "$C" ]]
mkdir -p -m 700 "$O" "$R/before/state" "$R/chome" "$R/ctmp"
[ "$(df -BG --output=avail / | tail -1 | tr -dc 0-9)" -ge 15 ] || { echo "ABORT disk < 15G"; false; }

step COPY "$(du -sh --exclude=tmp --exclude=cache $P | cut -f1)"
nice -n 10 ionice -c3 rsync -aHAX --numeric-ids --exclude=/tmp/ --exclude=/cache/ --exclude='*-shm' --exclude='*-wal' "$P/" "$C/" >"$O/copy.log" 2>&1 || [[ $? == 24 ]]
nice -n 10 python3 -I "$OPS/snapdb.py" "$P" "$C" >"$O/snapdb.log"
echo "snapdb ok=$(grep -c 'quick_check=ok' "$O/snapdb.log")"; ! grep -v 'quick_check=ok' "$O/snapdb.log"
python3 -I - "$C/state/openclaw.sqlite" <<'PY'
import sqlite3, sys
db = sqlite3.connect(sys.argv[1])  # copy only: simulate a clean stop
r=[]
for t in ("state_leases","agent_database_leases"):
    try: r.append(db.execute(f"delete from {t}").rowcount)
    except Exception as e: r.append(str(e))
try: db.execute("update gateway_boot_lifecycle set completed_at_ms=strftime('%s','now')*1000, outcome='clean_stop', reason='dry-run simulated stop' where completed_at_ms is null")
except Exception as e: r.append(str(e))
db.commit(); print("leases_removed", r)
PY
find "$C/tmp" -name '*.lock' -delete 2>/dev/null || true
cp -p "$C/openclaw.json" "$R/before/"; cp -p "$C/state/openclaw.sqlite" "$R/before/state/"
python3 -I "$OPS/compare.py" snapshot "$C" "$R/before/must-keep.json"
echo "-- schema before"; schema "$C"
# lossless-claw peer link points at the 11.7 runtime (not mounted in the container) -> repoint on the COPY to 12.3
for l in "$C"/npm/projects/*/node_modules/openclaw; do
  [ -L "$l" ] && [ "$(readlink "$l")" = "$U117/runtime/node_modules/openclaw" ] && ln -sfn "$U/runtime/node_modules/openclaw" "$l" && echo "copy peer relink: ${l#$C/}"
done

step VERSION; run version
step DOCTOR
run doctor >"$O/doctor-fix.log" 2>&1 || true
tail -3 "$O/doctor-fix.log"
grep -q 'DOCTOR_RC=0' "$O/doctor-fix.log" || { echo "DOCTOR not rc=0"; grep -iE 'error|fail|refus' "$O/doctor-fix.log" | tail -15; false; }
grep -iE 'plugin|updated|migrat|restart|heartbeat|skill|codeMode|tool ?search' "$O/doctor-fix.log" | cut -c1-200 | tail -40 > "$O/doctor-summary.txt" || true
echo "-- installedIndex after doctor:"
python3 -I -c "
import sqlite3,json
c=sqlite3.connect('file:$C/state/openclaw.sqlite?mode=ro',uri=True)
idx=json.loads(c.execute(\"select value_json from config_machine_state where state_key='plugins.installedIndex'\").fetchone()[0])['index']['installRecords']
[print(' ',k,v.get('version') or v.get('source')) for k,v in sorted(idx.items())]"

step PLUGINS_DRYRUN   # offline from staged cache, report only
for spec in codex brave-plugin deepseek-provider parallel-plugin typesafe perplexity-plugin; do
  run run plugins update "@openclaw/$spec@2026.12.3" --dry-run >"$O/$spec.dryrun.log" 2>&1 || true
  echo "  $spec: $(grep -iE 'would|up to date|error|refus' "$O/$spec.dryrun.log" | head -1 | cut -c1-150) $(grep -o 'RC=[0-9]*' "$O/$spec.dryrun.log" | tail -1)"
done
for spec in codex brave-plugin deepseek-provider parallel-plugin typesafe perplexity-plugin; do
  grep -qi 'up to date' "$O/$spec.dryrun.log" && continue
  run run plugins update "@openclaw/$spec@2026.12.3" >"$O/$spec.update.log" 2>&1 || true
  echo "  update $spec: $(grep -o 'RC=[0-9]*' "$O/$spec.update.log" | tail -1) $(grep -iE 'updated|error' "$O/$spec.update.log" | head -1 | cut -c1-150)"
done
for l in "$C"/npm/projects/*/node_modules/openclaw; do [ -L "$l" ] && echo "  peer ${l#$C/npm/projects/} -> $(readlink "$l")"; done

step VALIDATE
run run config validate >"$O/config-validate.log" 2>&1 || true; grep -o 'RC=[0-9]*' "$O/config-validate.log" | tail -1

step BOOT
run boot compat >"$O/boot-compat.out" 2>&1 || true; cat "$O/boot-compat.out"
if ! grep -q 'ready=1' "$O/boot-compat.out"; then
  echo "  boot with binding-compat failed, retry plain"; run boot plain >"$O/boot-plain.out" 2>&1 || true; cat "$O/boot-plain.out"
fi
for g in "$O"/gateway-*.log; do
  echo "-- ${g##*/}"
  grep -oE 'http server listening \([^)]*' "$g" | head -1 | cut -c1-300
  grep -E '\[gateway\] (gateway )?ready' "$g" | head -1 | cut -c1-120
  echo "   lossless: $(grep -c 'migration step complete' "$g") migration lines; errors=$(grep -iE 'lossless|\[lcm\]' "$g" | grep -ciE 'error|failed' || true)"
  echo "   warn/deprecat/compat (top):"; grep -iE 'deprecat|compat|warn|error|fail' "$g" | { grep -v 'loadFailedCount=0' || true; } | sed -E 's/[0-9]{9,}/<ID>/g' | cut -c1-220 | sort | uniq -c | sort -rn | head -15
done

step COMPARE
echo "-- schema after"; schema "$C"
python3 -I "$OPS/compare.py" compare "$R/before" "$C" "$U/runtime/node_modules/openclaw/skills" | tee "$O/compare.txt" || true
echo "-- config diff (all changed paths)"
python3 -I - "$R/before/openclaw.json" "$C/openclaw.json" <<'PY'
import json,sys
def flat(d,p=""):
    o={}
    if isinstance(d,dict):
        for k,v in d.items(): o.update(flat(v,p+"."+k if p else k))
    else: o[p]=d
    return o
a=flat(json.load(open(sys.argv[1]))); b=flat(json.load(open(sys.argv[2])))
sens=lambda k:any(x in k.lower() for x in("token","key","secret","password"))
for k in sorted(set(a)|set(b)):
    if a.get(k)!=b.get(k): print(" ",k,"|", "<R>" if sens(k) else str(a.get(k))[:80],"->", "<R>" if sens(k) else str(b.get(k))[:80])
PY
echo "-- codeMode/toolSearch in config after: $(grep -oiE '"(codeMode|toolSearch)"[^,}]*' "$C/openclaw.json" | tr '\n' ' ')"
echo "-- nano-banana-pro: entry=$(jq -c '.skills.entries["nano-banana-pro"] // "absent"' "$C/openclaw.json") ws=$(ls -d "$C"/workspace/skills/nano-banana-pro "$C"/workspace/.retired-skills-117/nano-banana-pro 2>/dev/null | sed "s|$C/||" | tr '\n' ' ')"
du -sh "$R" "$R/chome" 2>/dev/null; df -h / | tail -1
step DRYRUN_OK
