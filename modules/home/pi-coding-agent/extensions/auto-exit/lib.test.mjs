import assert from "node:assert/strict";
import { test } from "node:test";
import { decide, failed, isUserKey } from "./lib.mjs";

test("failed: error outcome, error/length stop; not aborted or ok", () => {
  for (const [input, expected] of [
    [{ outcome: "error" }, true],
    [{ outcome: "completed", stopReason: "length" }, true],
    [{ outcome: "completed", stopReason: "error" }, true],
    [{ outcome: "completed", stopReason: "stop" }, false],
    [{ outcome: "aborted", stopReason: "aborted" }, false],
  ]) assert.equal(failed(input), expected, JSON.stringify(input));
});

test("decide", () => {
  assert.equal(decide({ armed: true, failure: false }), "countdown");
  assert.equal(decide({ armed: true, failure: true }), "exit-now");
  assert.equal(decide({ armed: false, failure: true }), "stay");
});

test("isUserKey: only ASCII letters and digits count, terminal reports never", () => {
  for (const k of ["a", "Z", "7", "\x1b[200~paste\x1b[201~", "\x1b[Ia"]) assert.equal(isUserKey(k), true, JSON.stringify(k));
  for (const r of [
    "\r", "\x1b", "\x03", "\x1b[A", "\x1b[97;5u", "\x1bx", "ä", "\x1b[I", "\x1b[O", "\x1b[12;5R", "\x1b[?62;4c", "\x1b[?0u",
    "\x1b]11;rgb:0000/0000/0000\x1b\\", "\x1b]10;rgb:ffff/ffff/ffff\x07", "\x1b[97;1:3u", "\x1b[6;20;10t", "\x1b[?997;1n",
    "\x1b[<35;12;5M", "\x1b[?2026;2$y", "\x1bP>|kitty(0.35)\x1b\\", "\x1b]11;rgb:00", "\x1b[?62;4c\x1b[?0u\x1b[I", "",
  ]) assert.equal(isUserKey(r), false, JSON.stringify(r));
});
