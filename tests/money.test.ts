import { test } from "node:test";
import assert from "node:assert/strict";
import { formatKz } from "../src/shared/money.ts";

test("formata Kwanzas", () => {
  assert.equal(formatKz(0), "0,00 Kz");
  assert.equal(formatKz(1_000_000), "10 000,00 Kz");
  assert.equal(formatKz(-5), "-0,05 Kz");
});

test("recusa frações de cêntimo", () => {
  assert.throws(() => formatKz(10.5), RangeError);
});
