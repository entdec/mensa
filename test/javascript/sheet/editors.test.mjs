import { test } from "node:test"
import assert from "node:assert/strict"
import { registerSheetEditor } from "mensa/sheet"
import { parseForEditors, valueText, SheetEditors } from "mensa/components/sheet/editors"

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

// A sheet's editors over a model of one column and one row, without the page
function editorsFor(type, value) {
  const changes = []
  const sheet = {
    model: {
      columns: [{ key: "a", label: "A", type }],
      rows: [{ id: "1", a: value }],
      setCells: (cells) => changes.push(...cells)
    },
    view: { addIndex: () => 1 },
    rowAt: (row) => sheet.model.rows[row],
    renderer: { scrollIntoView() {}, cellAt: () => "cell" },
    element: { contains: () => false },
    render() {},
    focusGrid() {}
  }
  return { editors: new SheetEditors(sheet), changes }
}

test("typing starts an app editor registered with typing, with the character typed", async () => {
  const calls = []
  registerSheetEditor("typed", { typing: true, edit: (...args) => { calls.push(args); return Promise.resolve("x!") } })
  registerSheetEditor("untyped", { edit: () => Promise.resolve(null) })

  assert.equal(editorsFor("typed").editors.startsWithTyping(0), true)
  assert.equal(editorsFor("untyped").editors.startsWithTyping(0), false)
  assert.equal(editorsFor("unknown").editors.startsWithTyping(0), false)
  assert.equal(editorsFor("text").editors.startsWithTyping(0), true)

  const document = globalThis.document
  globalThis.document = { activeElement: null }
  try {
    const { editors, changes } = editorsFor("typed", "old")
    editors.edit(0, 0, "x")
    editors.edit(0, 0)
    await new Promise((resolve) => setTimeout(resolve))
    assert.deepEqual(calls, [["old", "cell", "x"]])
    assert.deepEqual(changes, [{ rowId: "1", key: "a", value: "x!" }])

    const opened = editorsFor("typed", "old")
    opened.editors.edit(0, 0)
    await new Promise((resolve) => setTimeout(resolve))
    assert.deepEqual(calls[1], ["old", "cell", null])
  } finally {
    globalThis.document = document
  }
})
