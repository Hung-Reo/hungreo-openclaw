# 2026-12-11 — Bot trong group không nhận câu gọi "cả 3 bạn"

- **Triệu chứng:** Hưng nhắn "cả 3 bạn, …" (09:05), chỉ Gemini trả lời; Claude VPS và Hermes im.
- **Root cause (VERIFIED):** bộ lọc trước AI so theo mẫu chữ; danh sách của Claude và Hermes thiếu "3 bạn". Gemini chạy `requireMention: false` nên nhận mọi tin.
- **Fix:** thêm 1 mẫu "3/ba bạn", "cả 3/ba" vào `access.json` (Claude VPS, Gemini Mac) và `mention_patterns` trong `~/.hermes/config.yaml`. Script + test: `tools/openclaw-ops/claude-wake-3ban-20261211/`.
- **Bẫy:** (1) `access.json` đọc lại mỗi tin, không cần restart, nhưng phải ghi atomic: JSON hỏng thì plugin dời file đi. (2) Hermes biên dịch mẫu lúc khởi động, cần restart. (3) Python `re` không cho lookbehind dài ngắn khác nhau, JS thì được. (4) Nơi sửa là danh sách câu gọi, không phải `owner-gate.mjs` (gác quyền tool).
- **Quy tắc:** thêm cách gọi chung mới thì sửa đủ cả ba bot, và test cả câu không được nhận ("13 bạn", "thứ ba bạn…").
- **Rollback:** chép lại file `*.bak-20261211-*-pre-wake-3ban` cạnh từng file cấu hình; Hermes cần restart thêm lần nữa.
- **Còn mở:** "cả 2 bạn" không nêu tên, bộ lọc chữ không biết là hai bạn nào.
- **UAT 11:36 PASS:** Hưng nhắn "cả 3 bạn ơi", cả ba bot nhận 11:36:13 và trả lời trong khoảng 21 giây.
- **Tác dụng phụ:** ghi `~/.hermes/config.yaml` khiến Hermes tự ngắt/nối lại Telegram (11:31:57 đến 11:32:09, khoảng 12 giây) mà vẫn nạp danh sách cũ (2 mẫu); phải `/restart` mới nạp đủ 3 mẫu. Lần sau xin GO nhớ nêu điểm này.
