import { test } from "node:test"
import assert from "node:assert/strict"
import { SheetModel } from "mensa/sheet/model"
import { SheetView } from "mensa/sheet/view"

const COLUMNS = [
  { key: "question", label: "Question", type: "text" },
  { key: "price", label: "Price", type: "number" },
  { key: "size", label: "Size", type: "choice", options: [{ value: "s", label: "Small" }, { value: "l", label: "Large" }] }
]

function sheet () {
  return new SheetModel({
    columns: COLUMNS,
    rows: [
      { id: "a", question: "One", price: 3, size: "s" },
      { id: "b", question: "Two", price: 1, size: "l" },
      { id: "c", question: "One", price: 1 },
      { id: "d", question: "", price: 2, size: "s" }
    ],
    locale: "en"
  })
}

function shown (view) {
  return Array.from({ length: view.length }, (_, i) => view.model.rows[view.modelIndex(i)].id)
}

test("unfiltered, display and model indexes are the same", () => {
  const view = new SheetView(sheet())

  assert.equal(view.filtered, false)
  assert.equal(view.length, 4)
  for (let i = 0; i <= 4; i++) {
    assert.equal(view.modelIndex(i), i)
    assert.equal(view.displayIndex(i), i)
  }
})

test("a column filter shows only the rows whose value is checked", () => {
  const view = new SheetView(sheet())
  view.setColumnFilter("question", new Set(["One"]))

  assert.equal(view.filtered, true)
  assert.deepEqual(shown(view), ["a", "c"])
  assert.equal(view.modelIndex(1), 2)
  assert.equal(view.displayIndex(2), 1)
  assert.equal(view.displayIndex(1), -1, "a hidden row has no display index")
  // The empty row below the last
  assert.equal(view.modelIndex(2), 4)
  assert.equal(view.displayIndex(4), 2)
  assert.deepEqual(view.columnFilter("question"), new Set(["One"]))
  assert.equal(view.columnFilter("price"), null)
})

test("a column's values are as shown: a choice by its label, a number as written", () => {
  const view = new SheetView(sheet())
  view.setColumnFilter("size", new Set(["Small"]))
  assert.deepEqual(shown(view), ["a", "d"])

  view.setColumnFilter("size", null)
  view.setColumnFilter("price", new Set(["1"]))
  assert.deepEqual(shown(view), ["b", "c"])
})

test("filters combine: a row is shown when it matches all", () => {
  const view = new SheetView(sheet())
  view.setColumnFilter("question", new Set(["One"]))
  view.setColumnFilter("price", new Set(["1"]))

  assert.deepEqual(shown(view), ["c"])

  view.setColumnFilter("question", null)
  assert.deepEqual(shown(view), ["b", "c"])
})

test("the errors filter shows the rows that had errors when it was applied", () => {
  const model = sheet()
  const view = new SheetView(model)
  view.setErrorsFilter(new Set(["b"]))
  assert.deepEqual(shown(view), ["b"])

  // b's error is fixed: it stays shown
  model.setCells([{ rowId: "b", key: "question", text: "Fixed" }])
  assert.deepEqual(shown(view), ["b"])

  view.setErrorsFilter(null)
  assert.equal(view.filtered, false)
  assert.deepEqual(shown(view), ["a", "b", "c", "d"])
})

test("a row edited, added or moved while filtered: edited stays, added shows, moved follows", () => {
  const model = sheet()
  const view = new SheetView(model)
  view.setColumnFilter("question", new Set(["One"]))

  model.setCells([{ rowId: "a", key: "question", text: "Other" }])
  assert.deepEqual(shown(view), ["a", "c"], "an edited row stays until the filter is applied again")

  const [added] = model.insertRows(3)
  assert.deepEqual(shown(view), ["a", "c", added])

  model.moveRows(["c"], 0)
  assert.deepEqual(shown(view), ["c", "a", added])

  model.deleteRows(["a"])
  assert.deepEqual(shown(view), ["c", added])
  model.undo()
  assert.deepEqual(shown(view), ["c", "a", added])

  view.setColumnFilter("question", new Set(["One"]))
  assert.deepEqual(shown(view), ["c"], "applied again, the rows are what they are now")
})

test("a hidden row deleted and undone is still hidden", () => {
  const model = sheet()
  const view = new SheetView(model)
  view.setColumnFilter("question", new Set(["One"]))
  model.deleteRows(["b"])
  model.undo()

  assert.deepEqual(shown(view), ["a", "c"])
})

test("new rows go after the last row shown", () => {
  const model = sheet()
  const view = new SheetView(model)
  assert.equal(view.addIndex(), 4)

  view.setColumnFilter("question", new Set(["One"]))
  assert.equal(view.addIndex(), 3)

  view.setColumnFilter("question", new Set(["Nothing"]))
  assert.equal(view.length, 0)
  assert.equal(view.addIndex(), 4)
})

test("clear() shows all rows", () => {
  const view = new SheetView(sheet())
  view.setColumnFilter("question", new Set(["One"]))
  view.setErrorsFilter(new Set(["a"]))
  view.clear()

  assert.equal(view.filtered, false)
  assert.deepEqual(shown(view), ["a", "b", "c", "d"])
  assert.equal(view.columnFilter("question"), null)
})

test("distinctValues counts the values, most common first (the empty one last of equals), as (Empty)", () => {
  const view = new SheetView(sheet())

  assert.deepEqual(view.distinctValues("question"), [
    { value: "One", text: "One", count: 2 },
    { value: "Two", text: "Two", count: 1 },
    { value: "", text: "(Empty)", count: 1 }
  ])
  assert.deepEqual(view.distinctValues("size"), [
    { value: "Small", text: "Small", count: 2 },
    { value: "Large", text: "Large", count: 1 },
    { value: "", text: "(Empty)", count: 1 }
  ])
})

test("distinctValues takes the empty text, and counts every row, filtered or not", () => {
  const view = new SheetView(sheet(), { emptyText: "(Leeg)" })
  view.setColumnFilter("question", new Set(["One"]))

  assert.deepEqual(view.distinctValues("question").map((value) => value.text), ["One", "Two", "(Leeg)"])
})

test("distinctValues respects limit and search", () => {
  const view = new SheetView(sheet())

  assert.deepEqual(view.distinctValues("question", { limit: 1 }).map((value) => value.value), ["One"])
  assert.deepEqual(view.distinctValues("question", { search: "tw" }).map((value) => value.value), ["Two"])
  assert.deepEqual(view.distinctValues("question", { search: "empty" }).map((value) => value.value), [""])
})

test("the model's clear and paste address the rows shown", () => {
  const model = sheet()
  const view = new SheetView(model)
  view.setColumnFilter("question", new Set(["One"]))

  model.clear({ top: 0, left: 1, bottom: 1, right: 1 }, { rows: view })
  assert.deepEqual(model.rows.map((row) => row.price), [undefined, 1, undefined, 2])
  model.undo()

  model.paste({ row: 0, col: 1 }, [["7"], ["8"], ["9"]], { rows: view })
  assert.deepEqual(model.rows.map((row) => row.id).slice(0, 3), ["a", "b", "c"])
  assert.equal(model.rows[0].price, 7)
  assert.equal(model.rows[1].price, 1, "a hidden row is skipped")
  assert.equal(model.rows[2].price, 8)
  assert.equal(model.rows[3].price, 9, "a row past the last shown is added after it")
  assert.equal(model.rows[4].id, "d")
  assert.deepEqual(shown(view), ["a", "c", model.rows[3].id])

  model.undo()
  assert.deepEqual(model.rows.map((row) => row.id), ["a", "b", "c", "d"])
})

test("a cell set in the empty row below the last adds a row at addAt", () => {
  const model = sheet()
  const view = new SheetView(model)
  view.setColumnFilter("question", new Set(["One"]))

  model.setCells([{ rowId: null, key: "question", text: "New" }], { addAt: view.addIndex() })
  assert.equal(model.rows[3].question, "New")
  assert.deepEqual(shown(view).length, 3)
  model.undo()
  assert.deepEqual(model.rows.map((row) => row.id), ["a", "b", "c", "d"])
})

test("at 400,000 rows a column filter is quick", (t) => {
  const columns = Array.from({ length: 11 }, (_, i) => ({ key: `c${i}`, label: `C${i}`, type: "text" }))
  const rows = Array.from({ length: 400000 }, (_, r) => [`r${r}`, ...columns.map((_, c) => `v${r % 7}-${c}`)])
  const model = SheetModel.fromCompact({ columns, rows })
  const view = new SheetView(model)

  let start = performance.now()
  view.setColumnFilter("c3", new Set(["v2-3"]))
  const filterTime = performance.now() - start
  assert.equal(view.length, Math.ceil((400000 - 2) / 7))

  start = performance.now()
  for (let i = 0; i < 100; i++) view.modelIndex(i * 500)
  view.displayIndex(399999)
  const lookups = performance.now() - start

  model.moveRows(["r9"], 0)
  start = performance.now()
  assert.equal(view.length, Math.ceil((400000 - 2) / 7))
  const rebuild = performance.now() - start

  start = performance.now()
  const values = view.distinctValues("c3")
  const distinctTime = performance.now() - start
  assert.equal(values.length, 7)

  t.diagnostic(`400k: setColumnFilter ${filterTime.toFixed(1)} ms, rebuild after a move ${rebuild.toFixed(1)} ms, distinctValues ${distinctTime.toFixed(1)} ms`)
  assert.ok(filterTime < 500, `setColumnFilter took ${filterTime} ms`)
  assert.ok(lookups < 50, `lookups took ${lookups} ms`)
  assert.ok(rebuild < 200, `rebuilding after a move took ${rebuild} ms`)
  assert.ok(distinctTime < 1000, `distinctValues took ${distinctTime} ms`)
})
