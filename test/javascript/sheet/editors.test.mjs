import { test } from "node:test"
import assert from "node:assert/strict"
import { registerSheetEditor } from "mensa/sheet"
import { parseForEditors, valueText } from "mensa/components/sheet/editors"

test("pasting into an app editor's column goes through its paste; refusing, throwing or no editor refuse", () => {
  registerSheetEditor("digit", { paste: (text) => /^\d$/.test(text) ? Number(text) : undefined })
  registerSheetEditor("broken", { paste: () => { throw new Error("no") } })
  const quiet = console.error
  console.error = () => {}
  try {
    assert.deepEqual(parseForEditors({ type: "digit" }, "4"), { value: 4 })
    assert.equal(parseForEditors({ type: "digit" }, "four"), null)
    assert.equal(parseForEditors({ type: "broken" }, "4"), null)
  } finally {
    console.error = quiet
  }
  assert.equal(parseForEditors({ type: "unknown" }, "4"), null)
  assert.equal(parseForEditors({ type: "number" }, "4"), undefined)
})

test("a value as text: an editor's text, an object as JSON, else as its type formats it", () => {
  registerSheetEditor("tagged", { text: (value) => `#${value}` })

  assert.equal(valueText({ type: "tagged" }, 3, "en"), "#3")
  assert.equal(valueText({ type: "unknown" }, { url: "a.png" }, "en"), '{"url":"a.png"}')
  assert.equal(valueText({ type: "date" }, "2026-12-31", "nl"), "31-12-2026")
  assert.equal(valueText({ type: "tagged" }, null, "en"), "")
})
