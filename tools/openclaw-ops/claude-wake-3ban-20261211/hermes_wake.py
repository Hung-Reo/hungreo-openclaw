#!/usr/bin/env python3
"""Thêm 1 mẫu gọi chung vào mention_patterns của Hermes. Chạy bằng user hung. dry-run | apply
Chèn đúng 1 dòng, giữ nguyên phần còn lại. Chỉ có hiệu lực sau khi Hermes khởi động lại.
Python re không cho lookbehind dài ngắn khác nhau nên tách "thứ"/"tháng"."""
import os, re, shutil, sys, time, yaml
F = os.path.expanduser("~/.hermes/config.yaml")
P = r"(?<!\bthứ )(?<!\btháng )\b(?:3|ba)\s+bạn\b|\bcả\s+(?:3|ba)(?=\s*(?:$|[,.!?:]|ơi))"
old = open(F, encoding="utf-8").read()
if P in old: sys.exit("Đã có mẫu, không làm gì")
lines = old.splitlines(1)
i = [n for n, l in enumerate(lines) if l.strip() == "mention_patterns:"]
if len(i) != 1: sys.exit(f"DỪNG: thấy {len(i)} khối mention_patterns")
j = i[0] + 1
while lines[j].lstrip().startswith("- "): j += 1
indent = lines[j-1][:len(lines[j-1]) - len(lines[j-1].lstrip())]
new = "".join(lines[:j] + [f"{indent}- '{P}'\n"] + lines[j:])
a, b = yaml.safe_load(old), yaml.safe_load(new)
def holder(d):
    if isinstance(d, dict):
        if "mention_patterns" in d: return d
        for v in d.values():
            r = holder(v)
            if r: return r
h = holder(b); assert h["mention_patterns"][-1] == P
ps = [re.compile(x, re.I) for x in h["mention_patterns"]]
def hit(t): return any(p.search(t) for p in ps)
for t in ["cả 3 bạn, cho mình biết","cả ba bạn ơi","3 bạn xem giúp","Ba bạn nghĩ sao","cả ba ơi","cả 3, xem giúp","Claude nói vậy, cả 3 bạn thấy sao","hi all","Hermes ơi"]: assert hit(t), t
for t in ["cả 13 bạn","23 bạn","Gemini xem giúp","hai bạn xem giúp","cả 2 bạn","thứ ba bạn rảnh không","tháng 3 bạn đi đâu","cả ba mẹ đều khoẻ","cả 30 người"]: 
    if t != "cả ba mẹ đều khoẻ": assert not hit(t), t
print("cả ba mẹ (mẫu cũ đã nhận sẵn):", hit("cả ba mẹ đều khoẻ"))
h["mention_patterns"].pop(); assert a == b, "khác ngoài ý muốn"
print("TEST OK; thêm dòng:", lines[j-1][:20], "... +", P)
if sys.argv[1:] == ["apply"]:
    bak = f"{F}.bak-{time.strftime('%Y%m%d-%H%M%S')}-pre-wake-3ban"
    shutil.copy2(F, bak); tmp = F + ".tmp-wake3"
    with os.fdopen(os.open(tmp, os.O_WRONLY|os.O_CREAT|os.O_EXCL, 0o600), "w", encoding="utf-8") as f: f.write(new); f.flush(); os.fsync(f.fileno())
    os.replace(tmp, F); print("APPLY OK, backup:", bak)
