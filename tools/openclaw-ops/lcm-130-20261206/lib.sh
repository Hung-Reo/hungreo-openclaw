# lib.sh — dùng chung cho 00/10/20/99 (source, không chạy riêng). Không in secret/chatId/nội dung chat.
# Kế thừa lcm-111-20261015 + lcm-120-20261025; khác: tự đọc core/runtime của từng profile từ ExecStart của unit
# (Suckhoe 2026.9.36, Rùa 2026.11.7 — 06/12/2026), không hardcode runtime.

FROM=1.2.0
TO=1.3.0
PKG=@martian-engineering/lossless-claw
OC=/home/hung/bin/openclaw

profile_vars() {
  P=$1
  case "$P" in
    suckhoe) PORT=18795 ;;
    hungreo) PORT=18789 ;;
    *) echo "ABORT: profile = suckhoe|hungreo"; return 1 ;;
  esac
  D=$HOME/.openclaw-$P
  U=openclaw-gateway-$P.service
  RUNTIME=$(systemctl --user show "$U" -p ExecStart --value | grep -oE '/home/hung/[^ ;]*/runtime/node_modules/openclaw' | head -1)
  CORE=$( [ -n "$RUNTIME" ] && jq -r .version "$RUNTIME/package.json" 2>/dev/null || echo unknown)
  # 11.x: plugins update + lệnh admin là offline-only, Doctor có thể tự restart (lesson 2026-11-24)
  case "$CORE" in 2026.1[0-9].*) OFFLINE_ONLY=1 ;; *) OFFLINE_ONLY=0 ;; esac
  DB=$(jq -r '.plugins.entries["lossless-claw"].config.dbPath // empty' "$D/openclaw.json"); DB=${DB/#\~/$HOME}; DB=${DB:-$D/lcm.db}
}

redact_stream() {
  sed -E 's/sessionKey=[^ ]+/sessionKey=<R>/g; s/chatId=[0-9-]+/chatId=<R>/g; s/telegram:(direct:|group:)?[0-9-]+/telegram:<R>/g; s/bot[0-9]+:[A-Za-z0-9_-]+/bot<R>/g; s/sk-[^ "]+/<R>/g; s/eyJ[^ "]+/<R>/g; s/[0-9]{9,}/<ID>/g'
}

oc_profile() {
  (
    for v in $(compgen -v OPENCLAW_ 2>/dev/null || true); do unset "$v"; done
    unset TELEGRAM_BOT_TOKEN
    set -a
    [ -f "$D/gateway.systemd.env" ] && . "$D/gateway.systemd.env"
    set +a
    OPENCLAW_PROFILE="$P" OPENCLAW_STATE_DIR="$D" OPENCLAW_CONFIG_PATH="$D/openclaw.json" \
    OPENCLAW_GATEWAY_PORT="$PORT" OPENCLAW_SYSTEMD_UNIT="$U" \
      timeout "${OC_TIMEOUT:-300}" "$OC" --profile "$P" "$@" < /dev/null
  )
}

# Lệnh offline-only (11.x): gateway vừa dừng có thể chưa nhả ownership → thử lại tối đa 6×10s
oc_offline() {
  local out i
  for i in 1 2 3 4 5 6; do
    out=$(oc_profile "$@" 2>&1) && { printf '%s\n' "$out"; return 0; }
    grep -qiE 'offline-only|ownership|owner' <<<"$out" || { printf '%s\n' "$out"; return 1; }
    echo "  (ownership chưa nhả, thử lại $i/6)" >&2; sleep 10
  done
  printf '%s\n' "$out"; return 1
}

# Chờ ready: marker log (9.x "[gateway] ready"; 11.7 có thể không in khi không ở chế độ defer)
# HOẶC http server listening + readyz 200. Trả 0 khi ready, in thời gian.
wait_ready() {
  local since=$1 max=${2:-96} i J
  for i in $(seq 1 "$max"); do
    J=$(journalctl --user -u "$U" --since "$since" --no-pager 2>/dev/null || true)
    if grep -qE '\[gateway\] (gateway )?(ready|startup complete)' <<<"$J" \
       || { grep -q 'http server listening' <<<"$J" && [ "$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$PORT/readyz")" = 200 ]; }; then
      echo "  ready sau ~$((i*5))s"; return 0
    fi
    [ "$(systemctl --user is-active "$U")" != failed ] || return 1
    sleep 5
  done
  return 1
}

# "spec installPath" của lossless-claw trong plugins.installedIndex
index_spec() {
  python3 - "$D/state/openclaw.sqlite" <<'PY'
import sqlite3,sys,json
c=sqlite3.connect("file:"+sys.argv[1]+"?mode=ro",uri=True)
row=c.execute("select value_json from config_machine_state where state_key='plugins.installedIndex'").fetchone()
r=json.loads(row[0]).get("index",{}).get("installRecords",{}).get("lossless-claw",{}) if row else {}
print(r.get("spec","none"), r.get("installPath","none"))
PY
}

# Ảnh chụp mọi plugin KHÁC lossless-claw (phải trùng trước/sau update)
other_plugins() {
  python3 - "$D/state/openclaw.sqlite" <<'PY'
import sqlite3,sys,json
c=sqlite3.connect("file:"+sys.argv[1]+"?mode=ro",uri=True)
row=c.execute("select value_json from config_machine_state where state_key='plugins.installedIndex'").fetchone()
idx=json.loads(row[0]).get("index",{}).get("installRecords",{}) if row else {}
print(json.dumps({k:[v.get("spec"),v.get("version"),v.get("installPath"),v.get("integrity")] for k,v in sorted(idx.items()) if k!="lossless-claw"},sort_keys=True))
PY
}

# Số liệu lcm.db (read-only): quick_check, đếm, summaries 24h/1h, index của 3 bảng 1.3.0 đụng tới
lcm_stats() {
  python3 - "$DB" <<'PY'
import sqlite3,sys
c=sqlite3.connect("file:"+sys.argv[1]+"?mode=ro",uri=True)
q=lambda s:c.execute(s).fetchone()[0]
print("  lcm quick_check:",q("pragma quick_check"))
print(f"  convs={q('select count(*) from conversations')} msgs={q('select count(*) from messages')} summaries={q('select count(*) from summaries')} pending={q('select count(*) from pending_summary_nodes')}")
for w in ("-24 hours","-1 hours"):
    n=c.execute("select count(*) from summaries where created_at >= datetime('now',?)",(w,)).fetchone()[0]
    print(f"  summaries created {w}: {n}")
print("  summaries by model 24h:",c.execute("select coalesce(model,'?'),count(*) from summaries where created_at >= datetime('now','-24 hours') group by 1").fetchall())
print("  tables:",q("select count(*) from sqlite_master where type='table'"))
print("  indexes:",[r[0] for r in c.execute("select name from sqlite_master where type='index' and tbl_name in ('messages','context_items','pending_summary_nodes') and name not like 'sqlite_autoindex%' order by 1")])
PY
}

# Job cron đến hạn trong N phút tới (đọc state/openclaw.sqlite cron_jobs.state_json.nextRunAtMs)
jobs_due() {
  python3 - "$D/state/openclaw.sqlite" "${1:-30}" <<'PY'
import sqlite3,sys,json,time,datetime
c=sqlite3.connect("file:"+sys.argv[1]+"?mode=ro",uri=True)
mins=int(sys.argv[2]); now=time.time()*1000; due=[]; nxt=None
try:
    rows=c.execute("select name,enabled,state_json from cron_jobs").fetchall()
except Exception as e:
    print(f"  cron_jobs: {e}"); sys.exit()
for name,en,st in rows:
    if not en: continue
    try: n=(json.loads(st or "{}") or {}).get("nextRunAtMs")
    except Exception: n=None
    if not n: continue
    if nxt is None or n<nxt[0]: nxt=(n,name)
    if n-now <= mins*60000: due.append((name,datetime.datetime.fromtimestamp(n/1000).strftime("%H:%M")))
print(f"  jobs enabled={sum(1 for r in rows if r[1])} due_in_{mins}m={len(due)} {due}")
if nxt: print(f"  next job: {nxt[1]} @ {datetime.datetime.fromtimestamp(nxt[0]/1000).strftime('%F %H:%M')}")
PY
}

# model-fetch theo giờ trong journal từ mốc $1
model_fetch_hourly() {
  journalctl --user -u "$U" --since "$1" --no-pager -o short-iso 2>/dev/null | grep 'model-fetch' \
    | awk '{print substr($1,1,13)}' | sort | uniq -c | tail -12
}

# Quota Codex (rate_limits mới nhất trong codex-home sessions), không in nội dung chat
codex_quota() {
  local f
  f=$(find "$D"/agents/*/agent/codex-home/sessions -name '*.jsonl' -mmin -1440 -printf '%T@ %p\n' 2>/dev/null | sort -n | tail -1 | cut -d' ' -f2-)
  [ -n "$f" ] || { echo "  codex quota: (không có session 24h qua)"; return 0; }
  python3 - "$f" <<'PY'
import json,sys
last=None
for line in open(sys.argv[1],errors="ignore"):
    if '"rate_limits"' not in line: continue
    try: o=json.loads(line)
    except Exception: continue
    def find(x):
        if isinstance(x,dict):
            if "rate_limits" in x: return x["rate_limits"], x
            for v in x.values():
                r=find(v)
                if r: return r
    r=find(o)
    if r: last=(o.get("timestamp"),r[0])
if last:
    rl=last[1] or {}
    print(f"  codex quota @ {last[0]}: primary={(rl.get('primary') or {}).get('used_percent')}% secondary={(rl.get('secondary') or {}).get('used_percent')}%")
else: print("  codex quota: (không thấy rate_limits)")
PY
}
