# Rùa (hungreo) 2026.11.7 → 2026.12.3 để dùng Sol 6.2 — dry-run trên bản sao (2026-12-06)

**Phạm vi (Hưng chọn 14:42 "Dry-run 12.3 ngay trên bản sao"):** chỉ dry-run trên bản sao. Live Rùa/Suckhoe không stop, không đổi config/model. Bản sao chạy trong Docker `--network none` (không xoay OAuth, không tốn API).

## Kết quả: CÓ ĐIỀU KIỆN — 3 việc phải xử lý trước cutover

| Hạng mục                                                      | Kết quả                                                                                                                                                            | Nhãn                                             |
| ------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ | ------------------------------------------------ |
| Runtime 12.3                                                  | `OpenClaw 2026.12.3 (c690870)`, node v24.22.1 đạt `engines >=24.16 <25`                                                                                            | VERIFIED                                         |
| `gpt-6.2-sol` trong manifest openai 12.3                      | **CÓ** (`dist/extensions/openai/openclaw.plugin.json`, cùng `gpt-6.2-astra`, `gpt-6.1-terra`); 11.7 không có                                                       | VERIFIED                                         |
| Doctor 12.3 trên bản sao                                      | rc=0, 242 s                                                                                                                                                        | VERIFIED                                         |
| Jobs                                                          | 50 → 50, không job nào đổi schedule/payload/nextRun; heartbeat-main giữ isolated + idleOnly                                                                        | VERIFIED                                         |
| Model / fallback / subagents / ownerAllowFrom / contextEngine | không đổi                                                                                                                                                          | VERIFIED                                         |
| nano-banana-pro                                               | entry vắng, thư mục vẫn ở `.retired-skills-117` (không bật lại)                                                                                                    | VERIFIED                                         |
| Config Doctor đổi                                             | `plugins.allow` **+ `skill-workshop`**; `meta.migrations.skillWorkshopPlugin/skillLibraryToolSplit`; `wizard.lastRun*`; `meta.lastTouchedVersion`                  | VERIFIED                                         |
| Code Mode / Tool Search                                       | không có khoá nào trong config sau Doctor; manifest 12.3 có `codeMode: "preferred"` ở mức model                                                                    | VERIFIED (config) / UNVERIFIED (hành vi runtime) |
| Schema                                                        | state 36 → 41, agent 38 → 43, lcm.db không đổi (quick_check ok)                                                                                                    | VERIFIED                                         |
| Boot gateway 12.3 (không mạng, không channel/cron)            | readyz 200 sau 76 s; **10 plugin**: codex, edu-review, hungreo-finance, lossless-claw, memory-core, openai, parallel, **skill-workshop (mới)**, telegram, typesafe | VERIFIED                                         |
| Plugin npm                                                    | brave/deepseek/parallel/typesafe → 12.3 (Doctor), perplexity → 12.3 (update), **codex KẸT 11.7**                                                                   | VERIFIED                                         |

## 3 việc chặn cutover (ISSUE-LOG)

1. **binding-compat.mjs (preload live) không chạy trên 12.3** — đọc cứng file chunk `dispatch-from-config-iPVBuUJ4.mjs` của 11.7 → gateway chết ngay khi khởi động. Cần viết lại cho chunk 12.3 (hoặc xác nhận 12.3 đã sửa upstream và bỏ preload). Boot không preload thì chạy được.
2. **codex plugin không lên 12.3 offline** — cần thêm `@openai/codex` vào npm-cache (dry-run chỉ cache `@openclaw/*`). Cutover thật có mạng thì có thể tự cài được, nhưng chưa thử; Doctor báo "data/settings upgrade is unfinished" cho codex. Đây là plugin chạy Sol → phải xanh trước khi đổi model.
3. **skill-workshop plugin được 12.3 tự bật + thêm vào `plugins.allow`** — cần Hưng quyết giữ hay tắt (11.7 từng gỡ curator Skill Workshop; Doctor còn gợi ý thêm `skill_workshop` vào `tools.allow`, mình KHÔNG làm).

## Rủi ro cutover ước tính

- Downtime: Doctor 4 phút + boot ~1,5 phút + plugin update → **~8–12 phút** (ASSUMPTION, từ số đo bản sao).
- RAM: gateway 12.3 trong container RSS 1,57 GiB, cảnh báo memory pressure ở cap 3 GiB (ASSUMPTION: host không cap thì ổn, cần theo dõi swap).
- Đổi model sang `openai/gpt-6.2-sol`: bước riêng, GO riêng, kiểm lượt thật `fallbackUsed=false` (lesson 24/11).
- Watcher hot-reload lỗi trên 11.7 — chưa kiểm trên 12.3.
- Chưa kiểm: Telegram, cron thật, Codex OAuth turn, hungreo-finance lệnh thật.

## Disk

- Bản sao `/home/hung/claude-dryrun-123-20261206` = **8,8 GB** (profile sau migrate + chome). Runtime staged `/home/hung/openclaw-upgrade-20261206-123` ≈ 1 GB (dùng lại cho cutover).
- Disk trống còn **12 GB** (< 15 GB runbook đòi cho cutover). Xoá bản sao (Hưng tự chạy, guardrail chặn agent `rm -r` path có `.openclaw`) → về ~21 GB. Ứng viên khác: `~/backups/hungreo-rollback-openclaw-117/20261124-143630.koE5tWHc` (6,0 GB, bản 9.36 trước cutover 11.7, đã quá 1 tuần runbook mục 7).

## Script

`ops/stage.sh` (stage runtime + cache), `ops/dryrun.sh` + `docker-run.sh` + `inner.sh` (copy → Doctor → plugin → boot), `ops/compare.py` (bản 11.7→12.3: so mọi job, thêm subagents/ownerAllowFrom/contextEngine/pluginsEnabled). `dryrun.sh` dừng ở bước in báo cáo (line 94, grep không khớp dưới `pipefail`); phần so sánh chạy tay sau, xem `evidence/compare-full.txt`, `evidence/analysis.txt`.

## Live trong lúc dry-run (VERIFIED 21:01)

Rùa: PID từ 14:37, NRestarts 0, readyz 200; job 15:04 (2 s), heartbeat 16:33/18:33/20:33 ok (28–44 s); 0 fallback/openrouter, 0 lỗi LCM, 0 `Invalid time value`, 0 summary mới (79 msg mới). Suckhoe: 3 lượt Telegram, 0 fallback, 0 summary mới.

## Vòng B 21:06 — gỡ 2 việc chặn (bản sao, VERIFIED)

- **H123-01 binding-compat:** upstream 12.3 vẫn trả "declined" rồi dừng → vẫn cần preload. Đã port `ops/preload/binding-compat.mjs` + `command-registry-gate.mjs` (staging `~/openclaw-upgrade-20261206-123/ops/preload/`). Boot bản sao có preload: ready 71 s, marker `PLUGIN_BINDING_DECLINE_FALLBACK_IN_MEMORY 2026.12.3`. **PASS**.
- **H123-02 codex:** prefetch `@openai/codex` 0.172.0 (+ linux-x64) vào cache staging. Bản sao: codex → 2026.12.3 RC=0, Doctor lần 2 rc=0 (259 s), validate OK, gateway nạp codex 12.3. **PASS**.
- Sau vòng B: 8 plugin npm đều ở 12.3/1.3.0; gateway 10 plugin. Bản sao 10 GB, disk trống 11 GB.
- Chưa test: lượt thật qua Codex app-server (cần mạng + OAuth thật = chỉ ở cutover), hành vi decline→agent với lượt thật.

## Cutover đã soạn — CHƯA CHẠY, chờ GO (06/12)

**Quyết định Hưng:** giữ `skill-workshop` trên 12.3; không thêm `skill_workshop` vào `tools.allow`. Model giữ `openai/gpt-6.1-sol` khi lên core; đổi 6.2 là bước riêng.

| Script (VPS `~/openclaw-upgrade-20261206-123/ops/`) | Việc                                                                          |
| --------------------------------------------------- | ----------------------------------------------------------------------------- |
| `cutover-123.sh apply`                              | Rùa 11.7 → 12.3, giữ 6.1. Tự rollback về 11.7 khi lỗi                         |
| `cutover-123.sh rollback <B>`                       | Rollback tay từ thư mục backup                                                |
| `switch-sol62-123.sh`                               | 6.1 → 6.2 (chỉ primary, fallback giữ). **GO riêng**, chỉ sau UPGRADE_OK + UAT |

Các pha của `cutover-123.sh` (khung là `cutover.sh` 11.7 đã PASS 24/11):

1. **PRECHECK** (chưa dừng gì): host, lock, readyz 2 bot, timer active, finance inactive, drop-in đang ở 11.7, model = 6.1. Guard disk ≥ 15 G và profile + 5 G. Gate preload 3/3, `--version` 12.3 qua preload, codex prefetch = 0.172.0. `profile-check idle` (không job chạy, không job đến hạn ≤ 20′), `writer-scan-access`. Soạn sẵn drop-in/finance/wrapper mới (`build_dispatch`, có assert).
2. **PRECOPY** rsync lúc đang chạy → **STOP_BACKUP**: dừng timer + gateway, chép lạnh `-c`, so 0 khác biệt, `quick_check` 3 DB, sha256 file quan trọng.
3. **SWAP**: profile 11.7 → `$B/profile` (giữ nguyên làm bản rollback), bản chép thành profile. Chụp must-keep từ bản 11.7 đã đóng băng.
4. **MIGRATE**: drop-in 12.3 + **HOLD** (`SKIP_CHANNELS/CRON`) trước Doctor; Doctor 600 s; Doctor tự bật gateway → dừng lại. `compare.py` (mọi job, model, fallback, subagents, ownerAllowFrom, contextEngine, plugin; chỉ chấp nhận thêm `skill-workshop`).
5. **PLUGINS** (gateway dừng, lệnh offline-only): dry-run 6 plugin @2026.12.3, chỉ update cái chưa lên; peer-links (codex dep `@openai/codex` 0.172.0, lossless-claw 1.3.0); validate; compare lần 2; quick_check; `models auth list` (retry 3) → `verify-auth` (chỉ OAuth).
6. **START_RESTRICTED** (vẫn HOLD): finance drop-in + wrapper 12.3, start, readyz + cmdline đúng entry 12.3, không mở 8787, Suckhoe PID/NRestarts không đổi, log có `PLUGIN_BINDING_DECLINE_FALLBACK_IN_MEMORY 2026.12.3`, plugin nạp có codex/lossless-claw/hungreo-finance/openai/telegram.
7. **MODEL_CHECK**: lượt thật `gpt-6.1-sol` → receipt `RUA_SOL61_OK`, provider openai, `fallbackUsed=false`, không api-key; journal 0 dòng fallback/openrouter/api-key.
8. **OPEN_TRAFFIC**: bỏ HOLD, restart, listener 8787, `channels status --probe` + verify-channel, gate chi phí lần 2, bật lại timer → **SUCCESS** `UPGRADE_OK backup=…` + `downtime_s`.

Lỗi ở bất kỳ pha nào sau PRECOPY → rollback: trả profile 11.7, drop-in, finance, wrapper; profile 12.3 dở dang giữ ở `post-cutover.*` (không xoá). Lỗi ở OPEN_TRAFFIC cũng rollback (bản 11.7 bỏ qua pha này).

Chạy (khi có GO):

```bash
cd ~/openclaw-upgrade-20261206-123 && nohup setsid bash ops/cutover-123.sh apply > cutover.out 2>&1 < /dev/null &
grep -E 'BACKUP_DIR|UPGRADE_OK|CUTOVER_FAILED|ROLLED_BACK|ROLLBACK_FAILED' cutover.out
```

**Đã kiểm (VERIFIED 06/12, không dừng gì):** `bash -n` 2 script (Mac + VPS, sha256 khớp); `build_dispatch` chạy trên bản chép unit live → diff đúng 4 dòng gateway (ExecStartPre, ExecStart, VERSION, PATH), 1 dòng finance, 1 nhánh wrapper (`bash -n` OK); các mục precheck đọc được: preload 3/3, `OpenClaw 2026.12.3 (c690870)`, codex 0.172.0, manifest có 6.2, model 6.1 + fallback OpenRouter, timer active, finance inactive, `idle=yes`; profile 6,6 G, disk 27 G.

**Chưa kiểm / có thể sai:**

- Lượt thật qua Codex app-server 12.3 + OAuth thật chỉ có ở MODEL_CHECK (bản sao không có mạng).
- Hành vi decline→agent với lượt Telegram thật.
- Downtime ước ~10–15′ (Doctor 4–5′ + boot 2 lần × ~1,5′ + plugin + lượt thật) — ASSUMPTION từ số đo bản sao.
- RAM: RSS 12.3 ~1,6 G trong container; host chưa đo.
- Gate chi phí có thể dương tính giả (H123-09) → rollback không cần thiết.
- Doctor trên profile live (6,6 G) có thể lâu hơn bản sao; timeout 600 s.
- Thư mục thử `~/openclaw-upgrade-20261206-123/dispatch-test.*` (bản chép unit, vài KB) còn lại; Hưng xoá khi tiện.

## Lần chạy 1 — 06/12 22:35 → ROLLED_BACK (VERIFIED)

Launcher `ops/launch-cutover.sh` (timer `hungreo-cutover-123`, GO Hưng 21:31). PRECHECK 22:35 → STOP 22:36:24 → MIGRATE 22:40 (Doctor tự restart, đã dừng lại) → PLUGINS 22:47 → START_RESTRICTED 22:49 → MODEL_CHECK 22:50: `model_receipt=ok gpt-6.1-sol RUA_SOL61_OK`. Gate chi phí (line 352) đếm 1 dòng = danh sách plugin có `openrouter` → CUTOVER_FAILED → ROLLED_BACK 22:52:12. Downtime ~16′. Rùa 11.7 khỏe (job 03:00/03:04 ok). Backup + trạng thái 12.3 dở: `~/backups/hungreo-rollback-openclaw-123/20261206-223503.cEqQQRyV` (8,5 G). Disk còn 17 G. Xem ISSUE H123-09.

## Lần chạy 2 — hẹn 07/12 22:35 (GO Hưng 05:14 "A, 22:35")

Gate chi phí đã thu hẹp (H123-10). Log cũ đổi tên `cutover.run1.out`; log mới `cutover.out`. Backup run 1 giữ tới khi run 2 xong.

### Kết quả lần 2 — UPGRADE_OK 07/12 05:33:57 (VERIFIED)

Chạy ngay theo Hưng 05:17 (huỷ timer 22:35). Downtime 920 s. Doctor tự restart (đã dừng lại), compare PASS 2 lần (jobs 50/50, chỉ +skill-workshop), plugin đã ở 12.3 (codex 0.172.0, lossless-claw 1.3.0, peer links OK), `oauth_only`, receipt `gpt-6.1-sol RUA_SOL61_OK` không fallback, gate chi phí 0 (gate hẹp), `telegram_probe=ok`. 11 plugin (thêm openrouter nạp sẵn + skill-workshop). RSS ~1,7 GB, swap 1,7/4 GB. Disk còn 9 G → Hưng xoá backup run 1. Backup rollback: `~/backups/hungreo-rollback-openclaw-123/20261207-051728.bDwoZpgu` (giữ ≥ 1 tuần). Chưa: UAT Telegram của Hưng, audit session pin trên schema sqlite 12.3, job đầu tiên 06:00+. Đổi 6.2 = GO riêng.
