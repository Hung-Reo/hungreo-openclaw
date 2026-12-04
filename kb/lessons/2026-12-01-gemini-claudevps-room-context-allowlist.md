# 01/12/2026 — Gemini ↔ ClaudeVPS: RoomContext thụ động, allowFrom đối xứng và log gate 3 tầng

Loại: telegram, bot-to-bot, allowlist, room-context, gemini-bridge, claude-vps, observability

## Catch-up nhanh

- **Issue canonical:** **`VPS-20261201-001` (`resolved`)** — `/home/hung/openclaw-shared/ops-issues/issues/VPS-20261201-001.json` (liên quan `VPS-20261103-001`).
- **Triệu chứng ban đầu:** Sau khi thêm `@hungreo_gemini_bot` vào group collab (`Group Privacy = Disabled`, `allowBots = "none"`), Gemini không thấy tin của Hermes & ClaudeVPS, và ClaudeVPS không thấy tin của Gemini (cả trong trích dẫn reply lẫn `RoomContext`).
- **Root cause đã xác minh ở 3 tầng (`VERIFIED`):**
  1. **Phía Mac (`gemini-telegram-bridge/server.ts`):** thiếu hoàn toàn bộ đệm `RoomContext` và thiếu log khi `evaluateInboundGate` drop → mọi tin không `@tag` bị bỏ qua im lặng. Khi copy `access.json`, group `id#dbb9b2` của Gemini cũng thiếu ID của ClaudeVPS (`id#0bfd2e`).
  2. **Phía VPS `claudebot` (`access.json`):** group `id#dbb9b2` thiếu ID của `@hungreo_gemini_bot` (`id#f48fe0`), nên cả `collab-gate.ts` (`bot_sender_not_in_group_allowFrom`) lẫn `room-context.ts` (`allowed(sender, p)`) đều loại bỏ tin Gemini và phần trích dẫn `telegram_reply`.
  3. **Tầng quan sát (`observability`):** `stderr` của plugin Telegram phía `ClaudeVPS` (`PID 2576339`) nối vào socket nên `collab_inbound_gate` không đọc trực tiếp được từ `journalctl`; trong khi Hermes `state.db` (`?mode=ro`) xác nhận Telegram Bot-to-Bot đang đẩy tin của Gemini bình thường.

## Sửa đổi đã áp dụng & Kiểm chứng

1. **Mac (`gemini-telegram-bridge`):**
   - Tạo `room-context.ts` (`GeminiRoomContext`, giới hạn 30 phút / 40 tin trong RAM, redact secret, thoát `< > &`) + `formatInboundGateLog` (`[Gate]` metadata-only).
   - Khác biệt chủ ý so với `claude-telegram-plugin/room-context.ts`: `allowedForPassiveContext` cho phép peer bot nằm trong `groups[id].allowFrom` vào **bộ nhớ thụ động (`context_only`) ngay cả khi `allowBots: "none"`**, nhưng tuyệt đối không biến `drop` thành `deliver` (vẫn chỉ Hưng `@tag` mới gọi được model, giữ chế độ `plan` chỉ đọc).
   - Thêm ID ClaudeVPS (`id#0bfd2e`) vào `groups[id#dbb9b2].allowFrom` của Gemini; `bun test` **84/84 PASS** (`421 expect()`), `bun build` **PASS**.
   - **Đã xác minh live:** Sau khi restart bridge (`PID 98956`), Gemini đọc được tin Hermes qua `RoomContext`.
2. **VPS `claudebot` (`~/.claude/channels/telegram-collab/access.json`):**
   - Sau GO của Hưng, backup `0600` và thêm `id#f48fe0` (`@hungreo_gemini_bot`) vào `groups[id#dbb9b2].allowFrom`. Top-level `allowFrom` (chỉ Hưng = 1) và `claude-collab.service` (`MainPID=2576265`, `NRestarts=0`) giữ nguyên, không restart.

## Quy tắc rút ra (Tránh lặp)

- **Kiểm đủ 3 tầng trước khi kết luận:** `Telegram update` (Privacy Mode, Bot-to-Bot Mini App) → `collab-gate` (`allowBots`, `allowFrom`, `botsRequireMention`) → `RoomContext` (bộ nhớ thụ động + `telegram_reply`).
- **Mỗi bot có danh sách peer đối xứng riêng:** Khi sao chép `access.json` từ bot A sang bot B, bot B thường thiếu chính ID của bot A trong `groups[id].allowFrom` và bot A chưa có ID của bot B. Luôn kiểm bằng `getMe`/token prefix băm SHA-256 ngắn.
- **Không dựa vào `allowBots: "mentions"` để nhận `RoomContext` thụ động:** Trong mô hình reviewer mời theo lượt (`allowBots: "none"`), phải tách quyền _được nghe thụ động vào `RoomContext`_ khỏi quyền _được kích hoạt model_.
- **Giữ nguyên ranh giới an toàn:** Không bao giờ đưa bot ID vào top-level `access.allowFrom` (chỉ dành cho người thật duyệt quyền qua DM), không lưu raw chat/user/bot ID vào repo public.

## Rollback

- **Mac:**
  - `cp ~/.gemini/channels/telegram-collab/access.json.bak-20261201-pre-claudevps-allowfrom ~/.gemini/channels/telegram-collab/access.json`
  - `cp ~/.gemini/channels/telegram-collab/backups/server.ts.bak-20261201-pre-roomctx tools/openclaw-ops/mac-collab-hub-20261103/gemini-telegram-bridge/server.ts`
- **VPS `claudebot`:**
  - `cp ~/.claude/channels/telegram-collab/access.json.bak-20261201-pre-gemini-allowfrom ~/.claude/channels/telegram-collab/access.json`

## Nghiệm thu thực tế (UAT PASS — 01/12/2026 14:31 VNT)

- **3 chiều thông suốt (`VERIFIED`):**
  - `ClaudeVPS` đã thấy trực tiếp tin của `@hungreo_gemini_bot`.
  - `Gemini` đã đọc được trọn vẹn tin giới thiệu lẫn trao đổi trước đó của cả `ClaudeVPS` và `Hermes` qua `GeminiRoomContext` (chế độ `allowBots: "none"`, `plan` chỉ-đọc).
  - `Hermes` thấy đầy đủ tin của cả phòng.
- **Xác nhận thêm về basic-group `message_id`:** Số thứ tự tin (`#598/#609` phía bridge Gemini vs `890` phía Claude/Hermes) lệch nhau giữa các bot account trong basic group (khớp bài học `2026-11-03`) — chỉ dùng làm neo nội bộ theo từng bot, không dùng ID của bot A làm anchor cho bot B.
- **Lưu ý vận hành nhẹ (mở rộng sau nếu cần):** Hiện `stderr` của plugin Telegram phía `ClaudeVPS` đang nối vào socket nên không đọc log `collab_inbound_gate` trực tiếp qua `journalctl`; nếu sau này cần debug sâu hơn phía `ClaudeVPS` thì có thể chuyển log JSON đó ra file riêng ở vòng bảo trì sau.
