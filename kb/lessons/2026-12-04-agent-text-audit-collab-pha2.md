# 04/12/2026 — AGENT-TEXT-AUDIT-0412 Pha 2: Chuẩn hoá RoomContext, khoá Write/Edit, tách AGENTS.md & chốt `inferenceBinding`

Loại: telegram, bot-to-bot, room-context, owner-gate, prompt-hygiene, hermes, claude-vps, gemini-bridge, inference-binding

## Catch-up nhanh

- **Issue canonical:** **`VPS-20261204-001` (`monitoring`, chờ UAT live trong group)** — `/home/hung/openclaw-shared/ops-issues/issues/VPS-20261204-001.json`.
- **Đóng đợt `inferenceBinding` (`Hungreo`, `VERIFIED — PASS`):**
  - Mốc `01/12 09:00` (`nvda-paper-100k-2026-12-01`, `deleteAfterRun=true`): receipt `status=ok`, `deliv=started`, `err=None`; `session_windows` `openai/gpt-6-luna` `status=done`, log `codex app-server wrote context-engine thread binding`, 0 fallback.
  - Mốc `02/12 05:30` (`3 GitHub Reports`, `openclaw-version-check-daily`): receipt `status=ok`, `lastDur=194706ms`, `consecutiveErrors=0`; `session_windows` `openai/gpt-5.6-sol` `status=done`, log `codex app-server wrote context-engine thread binding`, 0 fallback.
- **Hermes fallback OpenRouter (`01/12 11:34` & `02/12 07:23 / 13:09`):** `Codex reasoning-only stall after 3 attempts` / `Empty response after 3 retries` từ upstream Codex → kích hoạt fallback sang `openrouter/meta/muse-spark-1.3-contributor`. Từ sau restart `02/12 13:23` chưa ghi nhận thêm fallback.

## Nguyên nhân & Phát hiện Pha 1 → Pha 2

1. **`RoomContext` cắt 1000 ký tự & lộ `message_id` cục bộ:** Tin kiểm kê/bàn giao dài của `ClaudeVPS` và `Hermes` bị cắt cụt; `message_id` cục bộ trong block nhắc model khiến bot trích lệch số tin giữa các bot trong basic group.
2. **Kẽ hở `owner-gate.mjs` (`ClaudeVPS`):** `FREE_WRITE_DIRS` cho phép `Write`/`Edit` vào `~/collab-bot/memory` và `~/collab-bot/.claude/skills` ngay cả khi `trust.json` đang ở trạng thái `owner_group_with_room_context` (có dữ liệu không tin cậy từ room context).
3. **Ngữ cảnh tự nạp thừa:**
   - Mac (`hungreo-openclaw`): `AGENTS.md` gốc (~21.9 KB hướng dẫn upstream OpenClaw) tự nạp vào mọi lượt Gemini dù không liên quan vận hành VPS/collab. `CLAUDE.md` dòng 25 còn ghi `openclaw-gateway-nemotron` (đã xoá 25/11).
   - `ClaudeVPS`: nạp `~/.claude/CLAUDE.md` global của PC (chứa skill PC không có trên VPS), `COLLAB_PROTOCOL.md` trùng phần mention với `collab-gate.ts`, `memory/` còn `protocol-3-rounds.md` trùng và 3 file cũ.
   - `Hermes`: `AGENTS.md` (13.4 KB) **có** được nạp theo `WorkingDirectory=/home/hung/.hermes`; 101 `SKILL.md` chỉ nạp danh mục metadata qua `.skills_prompt_snapshot.json` (không nạp nội dung) → không xoá hàng loạt.
4. **Filter gọi nhóm `Hermes`:** `adapter.py` đã có `exclusive_bot_mentions: true` (mặc định) + `bots_require_mention: true`, nhưng `mention_patterns[1]` trong `config.yaml` thiếu cụm `các bạn` / `cả ba` / `ba bot` / `3 bot`.

## Sửa đổi đã áp dụng & Kiểm chứng

1. **Gemini (Mac — `hungreo-openclaw` & `gemini-telegram-bridge`):**
   - `room-context.ts`: tăng `MAX_TEXT` (`1000 → 2000`), ẩn `message_id` khỏi object gửi model (vẫn giữ chống trùng nội bộ); cập nhật `room-context.test.ts` (`bun test` **133/133 PASS** gồm toàn bộ suite collab hub; `bun build` **PASS**).
   - `~/.gemini/channels/telegram-collab/access.json` (backup `0600`): chuyển group collab `allowBots: "none" → "mentions"` (giữ `botsRequireMention: true`, `BotLoopGuard`, top-level `allowFrom` chỉ anh Hưng, chế độ `plan` chỉ-đọc).
   - Tách `AGENTS.md` upstream nguyên văn sang `docs/UPSTREAM_AGENTS.md`; thu gọn `AGENTS.md` thành con trỏ ngắn; cập nhật `CLAUDE.md` (trỏ `docs/UPSTREAM_AGENTS.md` và cập nhật dòng Nemo đã xoá).
   - Restart bridge (`PID 50326 → 69566`), polling `@hungreo_gemini_bot` sạch.
2. **ClaudeVPS (`claudebot`, `claude-collab.service`):**
   - `owner-gate.mjs` + `owner-gate.test.mjs`: bỏ miễn trừ `FREE_WRITE_DIRS` → chặn mọi `Write`/`Edit`/`MultiEdit`/`NotebookEdit` khi không có DM owner trust (`node --test` **10/10 PASS**; smoke-test trên VPS với `trust.json` thực tế trả `rc=2` cho cả `Write` và `Edit`).
   - `plugin-overlay/room-context.ts` (và bản mirror repo `claude-telegram-plugin/room-context.ts`): `MAX_TEXT = 2000`, cập nhật `MANIFEST.sha256`, `plugin-overlay.sh apply && check` **OK (0.0.7, 13 file)**.
   - Đổi tên `~/.claude/CLAUDE.md → CLAUDE.md.disabled-vps-20261204` trên VPS (giữ nguyên PC); rút gọn phần mention trùng trong `COLLAB_PROTOCOL.md`; xoá `memory/protocol-3-rounds.md`, archive 3 file cũ vào `memory/archive/`, cập nhật `MEMORY.md`.
   - Restart `claude-collab.service` (`PID 2576265 → 3179463`, `active`).
3. **Hermes (VPS — Gateway `0.23.3`, `hermes-gateway.service`):**
   - `config.yaml`: khai báo tường minh `exclusive_bot_mentions: true`, `bots_require_mention: true`, bổ sung `các bạn|cả ba|ba bot|3 bot` vào `mention_patterns[1]`; kiểm regex RED → GREEN (`Hi Claude/Gemini...` = `False`, `Các bạn/Cả ba bạn/...` = `True`).
   - `MEMORY.md` (`2548 → 2069` bytes): cập nhật trạng thái `RUUME` on hold / `third-eye` active, cập nhật host của `ClaudeVPS`/`Gemini`, rút gọn format bản tin sáng thành con trỏ về cron `a8340dc355ff`. Giữ nguyên `~/.hermes/AGENTS.md`, 101 skill và 22 batch `/memory pending` để Hưng duyệt thủ công.
   - Restart `hermes-gateway.service` (`PID 3002954 → 3180404`, `active`, `NRestarts=0`).

## UAT Pass Gate (Chờ xác nhận trực tiếp trên Telegram)

1. Gọi riêng 1 bot (`Hi Claude...` / `Hi Hermes...` / `Hi Gemini...`) → 2 bot còn lại im hẳn (kể cả không hiện retry error).
2. Gọi chung (`hi all` / `các bạn cho ý kiến`) → cả 3 bot thức, đọc tin dài (>1000 ký tự) không bị cắt cụt giữa chừng.
3. Bot-to-bot: `ClaudeVPS` hoặc `Hermes` tag `@hungreo_gemini_bot` → Gemini tự thức nhận bàn giao (có `BotLoopGuard`, vẫn khóa chế độ `plan` chỉ-đọc).

## Rollback nhanh

- **Mac:**
  - `cp ~/.gemini/channels/telegram-collab/access.json.bak-20261204-pre-pha2 ~/.gemini/channels/telegram-collab/access.json`
  - `cp ~/.gemini/channels/telegram-collab/backups/room-context*.bak-20261204-pre-pha2 tools/openclaw-ops/mac-collab-hub-20261103/gemini-telegram-bridge/`
  - Khôi phục `AGENTS.md` từ `docs/UPSTREAM_AGENTS.md` và restart bridge.
- **VPS `claudebot`:**
  - Khôi phục từ `~/backups/agent-text-audit-20261204/` (`owner-gate.mjs`, `COLLAB_PROTOCOL.md`, `plugin-overlay/`, `memory/`), `mv ~/.claude/CLAUDE.md.disabled-vps-20261204 ~/.claude/CLAUDE.md`, chạy `~/collab-hub/plugin-overlay.sh apply`, restart `claude-collab.service`.
- **VPS `hung` (`Hermes`):**
  - `cp ~/.hermes/config.yaml.bak-20261204-pre-pha2 ~/.hermes/config.yaml` và `cp ~/backups/agent-text-audit-hermes-20261204/MEMORY.md ~/.hermes/memories/MEMORY.md`, restart `hermes-gateway.service`.
