import { test } from "node:test"
import assert from "node:assert/strict"
import { SheetModel } from "mensa/sheet/model"

const COLUMNS = [
  { key: "question", label: "Question", type: "text", required: true },
  { key: "price", label: "Price", type: "number" },
  { key: "code", label: "Code", type: "text", readonly: true }
]

function sheet (options = {}) {
  return new SheetModel({
    columns: COLUMNS,
    rows: [
      { id: "a", question: "One", price: 3, code: "X1" },
      { id: "b", question: "Two", price: 1, code: "X2" },
      { id: "c", question: "Three", price: 2, code: "X3" }
    ],
    locale: "en",
    ...options
  })
}

test("nothing changed gives empty changes", () => {
  assert.deepEqual(sheet().changes(), { changed: {}, added: [], removed: [], order: null })
})

test("an edited row is changed, whole", () => {
  const model = sheet()
  model.setCells([{ rowId: "b", key: "question", text: "New" }])

  assert.deepEqual(model.changes().changed, { b: { id: "b", question: "New", price: 1, code: "X2" } })
})

test("an edit undone, or edited back, is no change", () => {
  const model = sheet()
  model.setCells([{ rowId: "b", key: "question", text: "New" }])
  model.undo()
  assert.deepEqual(model.changes().changed, {})

  model.setCells([{ rowId: "b", key: "question", text: "New" }])
  model.setCells([{ rowId: "b", key: "question", text: "Two" }])
  assert.deepEqual(model.changes().changed, {})
})

test("added rows carry the id of the row before them", () => {
  let model = sheet()
  const [id] = model.insertRows(1)
  model.setCells([{ rowId: id, key: "question", text: "Added" }])
  assert.deepEqual(model.changes().added, [{ id, question: "Added", price: null, code: null, after: "a" }])
  assert.deepEqual(model.changes().changed, {})

  model = sheet()
  const [top] = model.insertRows(0)
  model.setCells([{ rowId: top, key: "question", text: "Top" }])
  assert.equal(model.changes().added[0].after, null)

  model = sheet()
  const [first] = model.insertRows(1)
  const [second] = model.insertRows(2)
  model.setCells([{ rowId: first, key: "question", text: "1" }, { rowId: second, key: "question", text: "2" }])
  assert.deepEqual(model.changes().added.map((row) => [row.id, row.after]), [[first, "a"], [second, first]])
})

test("added rows left empty are left out, the next one follows the row before", () => {
  const model = sheet()
  const [empty] = model.insertRows(1)
  const [filled] = model.insertRows(2)
  model.setCells([{ rowId: filled, key: "question", text: "Filled" }])

  const { added } = model.changes()
  assert.deepEqual(added.map((row) => [row.id, row.after]), [[filled, "a"]])
  assert.ok(!added.some((row) => row.id === empty))

  model.setCells([{ rowId: empty, key: "question", text: "Now" }])
  assert.deepEqual(model.changes().added.map((row) => [row.id, row.after]), [[empty, "a"], [filled, empty]])
})

test("changes stay right through undo and redo of deletes and moves", () => {
  const model = sheet()
  model.setCells([{ rowId: "c", key: "question", text: "New" }])
  model.deleteRows(["c"])
  assert.deepEqual(model.changes(), { changed: {}, added: [], removed: ["c"], order: null })
  model.undo()
  assert.deepEqual(Object.keys(model.changes().changed), ["c"])
  assert.deepEqual(model.changes().removed, [])
  model.redo()
  assert.deepEqual(model.changes().removed, ["c"])
  assert.deepEqual(model.changes().changed, {})
})

test("removed rows are given rows only", () => {
  const model = sheet()
  model.deleteRows(["b"])
  assert.deepEqual(model.changes().removed, ["b"])

  const [id] = model.insertRows(1)
  model.deleteRows([id])
  const changes = model.changes()
  assert.deepEqual(changes.added, [])
  assert.deepEqual(changes.removed, ["b"])
})

test("order is set only when given rows moved", () => {
  const model = sheet()
  model.insertRows(0)
  model.deleteRows(["b"])
  assert.equal(model.changes().order, null)

  model.moveRows(["c"], 0)
  assert.deepEqual(model.changes().order, ["c", "a"])

  model.undo()
  assert.equal(model.changes().order, null)

  const other = sheet()
  other.moveRows(["c"], 0)
  assert.deepEqual(other.changes().order, ["c", "a", "b"])
  other.undo()
  assert.equal(other.changes().order, null)
})

test("a deleted column's values aren't in changed rows", () => {
  const model = sheet({
    columns: [...COLUMNS, { key: "note", label: "Note", type: "text", extra: true }],
    rows: [{ id: "a", question: "One", note: "x" }, { id: "b", question: "Two", note: "y" }],
    extraColumns: true
  })
  model.setCells([{ rowId: "b", key: "question", text: "New" }])
  model.deleteColumn("note")

  assert.deepEqual(model.changes().changed, { b: { id: "b", question: "New", price: null, code: null } })
})

test("fromCompact reads rows as arrays", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"], ["b", "Two", null, null]], locale: "nl" })

  assert.deepEqual(model.rows[0], { id: "a", question: "One", price: 3, code: "X1" })
  assert.deepEqual(model.toJSON().rows[1], { id: "b", question: "Two", price: null, code: null })
  assert.equal(model.locale, "nl")
  assert.deepEqual(model.changes(), { changed: {}, added: [], removed: [], order: null })
})

test("fromCompact refuses a row whose length isn't the columns' and its id", () => {
  assert.throws(() => SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"], ["b", "Two", 1]] }), /row 2/)
  assert.throws(() => SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1", "extra"]] }), /row 1/)
  assert.throws(() => SheetModel.fromCompact({ columns: COLUMNS, rows: [{ id: "a" }] }), /row 1/)
})

function large (count = 400000) {
  const columns = Array.from({ length: 11 }, (_, i) => ({ key: `c${i}`, label: `C${i}`, type: "text", extra: i > 0 }))
  const rows = Array.from({ length: count }, (_, r) => [`r${r}`, ...columns.map((_, c) => `v${r}-${c}`)])
  return SheetModel.fromCompact({ columns, rows, extraColumns: true })
}

test("at 400,000 rows a column is deleted and undone quickly, and changes nothing", (t) => {
  const model = large()

  let start = performance.now()
  model.deleteColumn("c3")
  const deleteTime = performance.now() - start
  start = performance.now()
  const changes = model.changes()
  const changesTime = performance.now() - start
  start = performance.now()
  model.undo()
  const undoTime = performance.now() - start

  t.diagnostic(`400k: deleteColumn ${deleteTime.toFixed(1)} ms, changes() ${changesTime.toFixed(1)} ms, undo ${undoTime.toFixed(1)} ms`)
  assert.deepEqual(changes, { changed: {}, added: [], removed: [], order: null })
  assert.ok(changesTime < 100, `changes() after deleteColumn took ${changesTime} ms`)
  assert.ok(deleteTime < 100, `deleteColumn took ${deleteTime} ms`)
  assert.equal(model.toJSON().rows[123456].c3, "v123456-3")
  assert.deepEqual(model.changes().changed, {})
})

test("at 400,000 rows deleting 200,000 and undoing each take under a second", (t) => {
  const model = large()
  const ids = model.rows.filter((_, index) => index % 2 === 1).map((row) => row.id)

  let start = performance.now()
  model.deleteRows(ids)
  const deleteTime = performance.now() - start
  assert.equal(model.rows.length, 200000)
  assert.equal(model.rows[1].id, "r2")

  start = performance.now()
  model.undo()
  const undoTime = performance.now() - start

  t.diagnostic(`400k: deleteRows of 200,000 ${deleteTime.toFixed(1)} ms, undo ${undoTime.toFixed(1)} ms`)
  assert.equal(model.rows.length, 400000)
  assert.ok(model.rows.every((row, index) => row.id === `r${index}`))
  assert.ok(deleteTime < 1000, `deleteRows took ${deleteTime} ms`)
  assert.ok(undoTime < 1000, `undo took ${undoTime} ms`)
})

// The best of a few runs: a garbage collection pause in one run says nothing
// about the operation, but an operation that is O(rows) is slow in every run.
function best(run, times = 3) {
  let fastest = Infinity
  for (let i = 0; i < times; i++) {
    const start = performance.now()
    run(i)
    fastest = Math.min(fastest, performance.now() - start)
  }
  return fastest
}

test("scales to 400,000 rows", () => {
  const columns = Array.from({ length: 11 }, (_, i) => ({ key: `c${i}`, label: `C${i}`, type: "text" }))
  const rows = Array.from({ length: 400000 }, (_, r) => [`r${r}`, ...columns.map((_, c) => `v${r}-${c}`)])
  const model = SheetModel.fromCompact({ columns, rows })

  let start = performance.now()
  for (let i = 0; i < 100; i++) model.setCells([{ rowId: `r${i * 3999}`, key: "c5", text: `edit ${i}` }])
  const edits = performance.now() - start

  let changes
  const changesTime = best(() => { changes = model.changes() })
  const deleteTime = best((i) => model.deleteRows([`r${7 + i}`]))

  assert.equal(Object.keys(changes.changed).length, 100)
  assert.ok(edits < 5000, `100 setCells took ${edits} ms`)
  assert.ok(changesTime < 100, `changes() took ${changesTime} ms`)
  assert.ok(deleteTime < 200, `deleteRows took ${deleteTime} ms`)

  let afterDelete
  const afterDeleteTime = best(() => { afterDelete = model.changes() })
  assert.deepEqual(afterDelete.removed, ["r7", "r8", "r9"])
  assert.ok(afterDeleteTime < 100, `changes() after deleteRows took ${afterDeleteTime} ms`)

  model.moveRows(["r500"], 10)
  let afterMove
  const afterMoveTime = best(() => { afterMove = model.changes() })
  assert.equal(afterMove.order.length, 399997)
  assert.ok(afterMoveTime < 100, `changes() after moveRows took ${afterMoveTime} ms`)
})
