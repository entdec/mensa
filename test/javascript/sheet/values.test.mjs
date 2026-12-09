import { test } from "node:test"
import assert from "node:assert/strict"
import { parseValue, formatValue, parseTSV, toTSV } from "mensa/sheet/values"

test("numbers as the locale writes them", () => {
  assert.deepEqual(parseValue("number", "3,5", "nl"), { value: 3.5, valid: true })
  assert.deepEqual(parseValue("number", "1.234,5", "nl"), { value: 1234.5, valid: true })
  assert.deepEqual(parseValue("number", "1,234.5", "en"), { value: 1234.5, valid: true })
  assert.deepEqual(parseValue("number", "-2", "en"), { value: -2, valid: true })
  assert.deepEqual(parseValue("number", "abc", "nl"), { value: "abc", valid: false })
})

test("a number beyond what's exact is kept as typed", () => {
  assert.deepEqual(parseValue("number", "12345678901234567890", "en"), { value: "12345678901234567890", valid: false })
  assert.deepEqual(parseValue("number", "-9007199254740992", "en"), { value: "-9007199254740992", valid: false })
  assert.deepEqual(parseValue("number", "9007199254740991", "en"), { value: 9007199254740991, valid: true })
})

test("a space only as a thousands separator", () => {
  assert.deepEqual(parseValue("number", "1 234,5", "nl"), { value: 1234.5, valid: true })
  assert.deepEqual(parseValue("number", "1\u00a0234,5", "nl"), { value: 1234.5, valid: true })
  assert.deepEqual(parseValue("number", "1\u202f234", "en"), { value: 1234, valid: true })
  assert.deepEqual(parseValue("number", "1 2", "nl"), { value: "1 2", valid: false })
  assert.deepEqual(parseValue("number", "12 34", "nl"), { value: "12 34", valid: false })
})

test("dates become ISO", () => {
  assert.deepEqual(parseValue("date", "31-12-2026", "nl"), { value: "2026-12-31", valid: true })
  assert.deepEqual(parseValue("date", "2026-12-31", "nl"), { value: "2026-12-31", valid: true })
  assert.deepEqual(parseValue("date", "12/31/2026", "en"), { value: "2026-12-31", valid: true })
  assert.deepEqual(parseValue("date", "31-02-2026", "nl"), { value: "31-02-2026", valid: false })
})

test("booleans", () => {
  assert.equal(parseValue("boolean", "ja", "nl").value, true)
  assert.equal(parseValue("boolean", "TRUE", "en").value, true)
  assert.equal(parseValue("boolean", "1").value, true)
  assert.equal(parseValue("boolean", "nee", "nl").value, false)
  assert.deepEqual(parseValue("boolean", "misschien", "nl"), { value: "misschien", valid: false })
})

test("text, including a leading =", () => {
  assert.deepEqual(parseValue("text", "=SUM(A1)"), { value: "=SUM(A1)", valid: true })
})

test("choices match a label or a value", () => {
  const column = { options: [{ value: "pay", label: "Betalen" }, { value: "skip", label: "Overslaan" }] }
  assert.deepEqual(parseValue("choice", "Betalen", "nl", column), { value: "pay", valid: true })
  assert.deepEqual(parseValue("choice", "skip", "nl", column), { value: "skip", valid: true })
  assert.deepEqual(parseValue("choice", "other", "nl", column), { value: "other", valid: false })
})

test("empty text is null", () => {
  for (const type of ["text", "number", "date", "boolean", "choice"]) {
    assert.deepEqual(parseValue(type, "", "nl"), { value: null, valid: true })
  }
})

test("formatting as the locale writes", () => {
  assert.equal(formatValue("number", 1234.5, "nl"), "1.234,5")
  assert.equal(formatValue("number", 1234.5, "en"), "1,234.5")
  assert.equal(formatValue("date", "2026-12-31", "nl"), "31-12-2026")
  assert.equal(formatValue("date", "2026-12-31", "en"), "12/31/2026")
  assert.equal(formatValue("boolean", true, "nl"), "ja")
  assert.equal(formatValue("boolean", false, "en"), "no")
  assert.equal(formatValue("choice", "pay", "nl", { options: [{ value: "pay", label: "Betalen" }] }), "Betalen")
  assert.equal(formatValue("text", null, "nl"), "")
  assert.equal(formatValue("number", "abc", "nl"), "abc")
})

test("parseTSV", () => {
  assert.deepEqual(parseTSV("a\tb\r\nc\td\r\n"), [["a", "b"], ["c", "d"]])
  assert.deepEqual(parseTSV("a\tb\nc\td"), [["a", "b"], ["c", "d"]])
  assert.deepEqual(parseTSV('"x\ty"\t"line1\nline2"'), [["x\ty", "line1\nline2"]])
  assert.deepEqual(parseTSV('"say ""hi"""'), [['say "hi"']])
  assert.deepEqual(parseTSV("a\t\tb"), [["a", "", "b"]])
  assert.deepEqual(parseTSV(""), [])
})

test("parseTSV edge cases", () => {
  assert.deepEqual(parseTSV('"a\r\nb"\tc\r\n'), [["a\r\nb", "c"]])
  assert.deepEqual(parseTSV("a\rb\rc"), [["a"], ["b"], ["c"]])
  assert.deepEqual(parseTSV("a\t"), [["a", ""]])
  assert.deepEqual(parseTSV("a\t\nb\t"), [["a", ""], ["b", ""]])
  // A quote that is never closed is read literally; what follows is parsed as usual.
  assert.deepEqual(parseTSV('"'), [['"']])
  assert.deepEqual(parseTSV('"abc'), [['"abc']])
  assert.deepEqual(parseTSV('a\t"b\tc\nd'), [["a", '"b', "c"], ["d"]])
  assert.deepEqual(parseTSV('"ok"\t"abc\nd'), [["ok", '"abc'], ["d"]])
})

test("toTSV quotes and round-trips", () => {
  assert.equal(toTSV([["a", "b"], ["c", "d"]]), "a\tb\nc\td")
  const grid = [["x\ty", "line1\nline2"], ['say "hi"', ""]]
  assert.equal(toTSV(grid), '"x\ty"\t"line1\nline2"\n"say ""hi"""\t')
  assert.deepEqual(parseTSV(toTSV(grid)), grid)
})
