# Nâng lossless-claw (LCM) 1.2.0 → 1.3.0 — Suckhoe + Rùa xong (2026-12-06)

**GO:** Hưng 06/12 14:10 "Go cho LCM nha bạn." — chỉ plugin lossless-claw. Không đụng core, model, auth, fallback, plugin khác, Hermes.
**Kế thừa:** `lcm-111-20261015` (khung stop-first/backup/99) + `lcm-120-20261025` (oc_profile, relink peer, redact).

## Kết quả Suckhoe (VERIFIED 06/12 14:18–14:21 VNT)

| Mục                                                     | Trước           | Sau                                                              |
| ------------------------------------------------------- | --------------- | ---------------------------------------------------------------- |
| lossless-claw (index + package.json)                    | 1.2.0           | **1.3.0**                                                        |
| Core Suckhoe                                            | 2026.9.36       | 2026.9.36 (không đổi)                                            |
| Peer `openclaw` của plugin                              | → runtime 9.36  | → runtime 9.36                                                   |
| Plugin khác (sha của installedIndex trừ LCM)            | d5c800c8d68c    | d5c800c8d68c                                                     |
| `openclaw.json`                                         | 786032d2c63d    | 786032d2c63d, 0 key đổi                                          |
| lcm.db quick_check / msgs / summaries                   | ok / 12140 / 90 | ok / 12140 / 90                                                  |
| Index trên messages/context_items/pending_summary_nodes | 7               | 13 (+6)                                                          |
| Bảng mới                                                | —               | `lcm_expansion_grants`, `lcm_expansion_grant_bindings`           |
| Migration lần đầu                                       | —               | 6 bước + `repairContextItemOrdinals` v1, tổng ~22 ms (DB 102 MB) |

- Downtime ≈ **87 s** (stop 14:18:31 → ready 14:19:26); ready sau ~55 s; readyz 200; healthcheck timer active lại.
- Từ lúc start: 0 lỗi LCM, 0 dòng fallback/openrouter/api-key, 0 model-fetch, NRestarts 0, RSS 1195 MiB, swap tiến trình 0.
- Backup: `/home/hung/backups/lcm-130-suckhoe-20261206-141807` (126 MB: config, state sqlite, lcm.db, tgz npm 1.2.0, SHA256SUMS).
- Baseline LCM: summaries 24h = 0 (bản cuối 29/11), model-fetch 12h trước upgrade = 0, quota Codex lần đọc cuối 11% (5h) / 41% (tuần).
- Bằng chứng: `evidence/00_precheck.txt`, `evidence/10_suckhoe.log`, `evidence/20_after_suckhoe.txt`.

## Kết quả Rùa / hungreo (VERIFIED 06/12 14:34–14:39 VNT, GO Hưng 14:27 "làm luôn cho Rùa", bỏ soak)

- Core 2026.11.7 (khác Suckhoe). Chạy sau heartbeat 14:33 (57 s, ok), trước job 15:04.
- Dry-run offline sau stop: `Would update lossless-claw: 1.2.0 -> 1.3.0`, không cần retry ownership.
- 1.2.0 → **1.3.0**; plugin khác không đổi; config 0 key đổi; peer → runtime 11.7. Cảnh báo `Plugin runtime compatibility [host-patch]/[runtime-code-generation]` của 11.7 khi cài là thông tin, không chặn.
- Downtime ≈ **155 s** (stop 14:36:13 → ready, ready sau ~80 s). Migration lần đầu ≈ 7,9 s (`registerMs=7870`), lâu nhất `backfillMessageIdentityHashes` 7,2 s, index created_at 0,43 s, `repairContextItemOrdinals` 83 ms.
- 9 plugin nạp (codex, edu-review, hungreo-finance, lossless-claw, memory-core, openai, parallel, telegram, typesafe); readyz 200; NRestarts 0; timer active; 0 fallback/openrouter/api-key; 0 `Invalid time value`; lcm quick_check ok; index 7 → 13; 2 bảng grant mới.
- Lỗi trong log đều có từ trước: watcher hot-reload "watch observation worker stopped" (đã biết từ 24/11), `usage-cost-cache` (38 lần trước upgrade).
- Backup: `/home/hung/backups/lcm-130-hungreo-20261206-143453` (1,2 GB). Bằng chứng: `evidence/00_precheck_hungreo.txt`, `evidence/10_hungreo.log`, `evidence/20_after_hungreo.txt`.
- Script đã vá cho 11.7: `oc_offline` (retry khi chưa nhả ownership), `wait_ready` (marker hoặc listening + readyz 200 — 11.7 chỉ in "gateway ready" ở chế độ defer).

## Script (chạy trên VPS trong `~/ops/lcm-130-20261206/`)

| File                                  | Việc                                                                                                                                                                                                                           |
| ------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `lib.sh`                              | Dùng chung: tự đọc runtime/core từ `ExecStart` của unit (không hardcode), `OFFLINE_ONLY=1` khi core 11.x                                                                                                                       |
| `00_precheck.sh [bot…]`               | Read-only. Dry-run `plugins update` chỉ khi core 9.x (11.x từ chối lúc online)                                                                                                                                                 |
| `10_upgrade.sh <bot>`                 | Stop-first. Core 11.x: dry-run **sau** khi stop. Chặn job đến hạn ≤ 20′, chặn đổi plugin khác, chặn gateway tự chạy lại, chặn khoá cấm. Chờ ready ≤ 480 s. Lỗi sau update → tự chạy `99 hard`. `hungreo` cần `ALLOW_HUNGREO=1` |
| `20_verify.sh <bot>`                  | Read-only, chạy lại được khi soak                                                                                                                                                                                              |
| `99_rollback.sh <bot> soft\|hard <B>` | soft = cài lại 1.2.0 giữ DB; hard = khôi phục từ backup (≤ 3 giờ, sau đó cần `force`)                                                                                                                                          |

Chạy: `nohup setsid bash 10_upgrade.sh <bot> > 10_<bot>.log 2>&1 < /dev/null &`, theo dõi marker `OK 10|FAILED|ABORT|ROLLED_BACK|ROLLBACK_FAILED`.

## Bước tiếp

1. **Hưng UAT Suckhoe:** 1 câu thường + 1 câu hỏi lại chuyện cũ; `/status` (model, không fallback).
2. **Soak 2–4 giờ**, gồm heartbeat 14:50: chạy lại `20_verify.sh suckhoe`; chú ý `summaries created -1 hours` và `model-fetch` — 1.3.0 khi `freshTailMaxTokens` không đặt sẽ giới hạn fresh tail 25% token budget → có thể nén dồn mấy giờ đầu.
3. Rùa (core 11.7): cần GO riêng. Đường offline (dry-run sau stop) **chưa chạy thật**; DB 1.2 GB → migration lâu hơn; heartbeat 2h → hẹn ngay sau một lượt.

## What could still be wrong

- Rollback soft (1.2.0 trên DB đã migrate 1.3.0) chưa thử — ASSUMPTION theo review (chỉ thêm index/bảng + sửa ordinal một lần). Hard rollback cũng chưa chạy thật lần nào cho bộ này.
- Chưa có lượt model thật nào qua LCM 1.3.0 (inbound 0 lúc verify) — nén dồn do mặc định fresh tail mới chỉ lộ khi có lượt.
- Dòng "relink peer" trong log 10 in ra dù npm đã tự link đúng; kết quả cuối VERIFIED đúng (symlink → runtime 9.36), lý do điều kiện so sánh sai chưa tra.
- `/tmp/openclaw/lossless-claw-*.log` dùng chung cho 2 bot; đếm lỗi từ file này không tách theo profile.
