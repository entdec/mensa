import { test } from "node:test"
import assert from "node:assert/strict"
import { registerSheetEditor, sheetEditor } from "mensa/sheet"

test("an editor registered by name is found by it, others aren't", () => {
  const stars = { render: (value) => "★".repeat(value), edit: async () => 3, paste: (text) => Number(text) }
  registerSheetEditor("stars", stars)

  assert.equal(sheetEditor("stars"), stars)
  assert.equal(sheetEditor("image"), undefined)
})

test("registering tells the page's sheets", () => {
  const events = []
  globalThis.document = { dispatchEvent: (event) => events.push(event) }
  try {
    registerSheetEditor("color", { render: (value) => value })
  } finally {
    delete globalThis.document
  }

  assert.equal(events.length, 1)
  assert.equal(events[0].type, "mensa:sheet-editor")
  assert.equal(events[0].detail.name, "color")
})

test("an editor needs a name", () => {
  assert.throws(() => registerSheetEditor("", {}), /name/)
})
