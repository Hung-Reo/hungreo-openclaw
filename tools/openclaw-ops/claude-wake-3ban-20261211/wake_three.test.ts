// Chạy: ACCESS=<bản chép access.json> GATE=<collab-gate.ts đang chạy> bun test wake_three.test.ts
import { test, expect } from "bun:test";
import { readFileSync } from "node:fs";
const { evaluateInboundGate } = await import(process.env.GATE!);
const before = JSON.parse(readFileSync(process.env.ACCESS!, "utf8"));
const PATTERN = /PATTERN = r"(.*)"/.exec(
  readFileSync(import.meta.dir + "/wake_three.py", "utf8"),
)![1];
const after = structuredClone(before);
const gid = Object.keys(after.groups).find((k) => after.groups[k].roomContext)!;
after.groups[gid].mentionPatterns.push(PATTERN);
const OWNER = Number(before.allowFrom[0]);
const botId = Number(
  before.groups[gid].allowFrom.find((x: string) => /^\d+$/.test(x) && x !== String(OWNER)),
);
const run = (access: unknown, text: string, from: unknown = { id: OWNER, is_bot: false }) =>
  evaluateInboundGate({
    access,
    botUsername: "hungreo_claude_bot",
    loopGuard: { admit: () => ({ allowed: true }) },
    ctx: { from, chat: { id: Number(gid), type: "group" }, message: { message_id: 1, text } },
  }).action;

for (const t of [
  "cả 3 bạn, cho mình biết đặc tính chủ chốt",
  "cả ba bạn ơi",
  "3 bạn xem giúp",
  "Ba bạn nghĩ sao?",
  "Nhờ cả 3  bạn nhé",
  "cả ba ơi",
  "cả 3, xem giúp",
  "nhờ cả ba",
]) {
  test(`NHẬN: ${t}`, () => {
    expect(run(before, t)).toBe("drop");
    expect(run(after, t)).toBe("deliver");
  });
}
for (const t of [
  "cả 13 bạn",
  "23 bạn đăng ký",
  "Gemini xem giúp",
  "Hermes ơi",
  "Gemini và Hermes, hai bạn xem giúp",
  "thứ ba bạn rảnh không",
  "tháng 3 bạn đi đâu",
  "3 bạnh",
  "cả ba mẹ đều khoẻ",
  "cả 30 người",
  "hôm nay trời đẹp",
]) {
  test(`IM: ${t}`, () => {
    expect(run(before, t)).toBe("drop");
    expect(run(after, t)).toBe("drop");
  });
}
for (const t of ["2 bạn xem giúp", "các bạn ơi", "hi all", "claude ơi"]) {
  test(`GIỮ NGUYÊN (đã nhận từ trước): ${t}`, () => {
    expect(run(before, t)).toBe("deliver");
    expect(run(after, t)).toBe("deliver");
  });
}
test("người lạ gọi: IM", () =>
  expect(run(after, "cả 3 bạn ơi", { id: 1, is_bot: false })).toBe("drop"));
test('bot khác nói "cả 3 bạn": IM', () =>
  expect(run(after, "cả 3 bạn ơi", { id: botId, is_bot: true })).toBe("drop"));
