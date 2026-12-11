#!/usr/bin/env python3
"""Thêm/gỡ 1 mẫu gọi chung "3 bạn" trong access.json của ClaudeVPS. Chạy bằng user claudebot.
  dry-run  in diff, không ghi   | apply  backup + ghi atomic   | rollback <file backup>
Plugin đọc lại access.json ở mỗi tin nên không cần restart. Phải ghi atomic: plugin gặp JSON
dở dang sẽ dời file đi và chạy với cấu hình trống."""
import difflib, json, os, shutil, sys, time

F = os.path.expanduser(os.environ.get("ACCESS_FILE", "~/.claude/channels/telegram-collab/access.json"))
PATTERN = r"(?<!(?:thứ|tháng)\s)\b(?:3|ba)\s+bạn\b|\bcả\s+(?:3|ba)(?=\s*(?:$|[,.!?:]|ơi))"

def write(text):
    json.loads(text)
    tmp = F + ".tmp-wake3"
    fd = os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, "w", encoding="utf-8") as h:
        h.write(text); h.flush(); os.fsync(h.fileno())
    os.replace(tmp, F)

def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "dry-run"
    old = open(F, encoding="utf-8").read()
    if mode == "rollback":
        write(open(sys.argv[2], encoding="utf-8").read()); print("ROLLBACK OK"); return
    d = json.loads(old)
    live = [g for g in d["groups"].values() if g.get("roomContext")]
    if len(live) != 1:
        sys.exit(f"DỪNG: cần đúng 1 group đang dùng, thấy {len(live)}")
    if PATTERN in live[0]["mentionPatterns"]:
        print("Đã có mẫu, không làm gì"); return
    live[0]["mentionPatterns"].append(PATTERN)
    new = json.dumps(d, ensure_ascii=False, indent=2) + "\n"
    base = json.dumps(json.loads(old), ensure_ascii=False, indent=2) + "\n"
    print("".join(difflib.unified_diff(base.splitlines(1), new.splitlines(1), "truoc", "sau", n=1)))
    print("chỉ khác định dạng ngoài diff trên:", base != old)
    if mode == "apply":
        bak = f"{F}.bak-{time.strftime('%Y%m%d-%H%M%S')}-pre-wake-3ban"
        shutil.copy2(F, bak); write(new); print("APPLY OK, backup:", bak)
main()
