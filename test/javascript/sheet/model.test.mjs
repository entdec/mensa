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

function ids (model) {
  return model.rows.map((row) => row.id)
}

function column (model, key) {
  return model.columns[model.columnIndex(key)]
}

test("given rows keep their ids, rows without one or with a duplicate get new ones", () => {
  const model = new SheetModel({
    columns: COLUMNS,
    rows: [{ id: "a", question: "One" }, { question: "Two" }, { id: "a", question: "Three" }]
  })

  assert.equal(model.rows[0].id, "a")
  assert.match(model.rows[1].id, /^r_[0-9a-z]{8}$/)
  assert.match(model.rows[2].id, /^r_[0-9a-z]{8}$/)
  assert.notEqual(model.rows[1].id, model.rows[2].id)
  assert.equal(model.rows[2].question, "Three")
})

test("the given columns and rows are copied, not changed", () => {
  const columns = [{ key: "note", label: "Note", type: "text", extra: true }]
  const rows = [{ id: "a", note: "x" }]
  const model = new SheetModel({ columns, rows, extraColumns: true })

  model.setCells([{ rowId: "a", key: "note", text: "y" }])
  model.renameColumn("note", "Remark")

  assert.equal(rows[0].note, "x")
  assert.equal(columns[0].label, "Note")
})

test("a value that doesn't fit its type is kept as typed and invalid", () => {
  const model = sheet()

  model.setCells([{ rowId: "a", key: "price", text: "abc" }])
  assert.equal(model.rows[0].price, "abc")
  assert.equal(model.invalid("a", "price"), true)

  model.setCells([{ rowId: "a", key: "price", text: "1,234.5" }])
  assert.equal(model.rows[0].price, 1234.5)
  assert.equal(model.invalid("a", "price"), false)
})

test("values given that don't fit their type are invalid", () => {
  const model = new SheetModel({
    columns: [
      { key: "price", label: "Price", type: "number" },
      { key: "day", label: "Day", type: "date" },
      { key: "done", label: "Done", type: "boolean" },
      { key: "size", label: "Size", type: "choice", options: [{ value: "s", label: "Small" }] }
    ],
    rows: [
      { id: "a", price: 2, day: "2026-12-31", done: true, size: "s" },
      { id: "b", price: "two", day: "someday", done: "maybe", size: "huge" }
    ],
    locale: "en"
  })

  for (const key of ["price", "day", "done", "size"]) {
    assert.equal(model.invalid("a", key), false, key)
    assert.equal(model.invalid("b", key), true, key)
  }
})

test("a cell starting with = is text", () => {
  const model = sheet()
  model.setCells([{ rowId: "a", key: "question", text: "=SUM(A1)" }])
  assert.equal(model.rows[0].question, "=SUM(A1)")
  assert.equal(model.invalid("a", "question"), false)
})

test("an empty required cell is invalid in a filled row, not in an empty one", () => {
  const model = new SheetModel({ columns: COLUMNS, rows: [{ id: "a", price: 2 }, { id: "b" }] })

  assert.equal(model.invalid("a", "question"), true)
  assert.equal(model.invalid("b", "question"), false)
  assert.equal(model.invalid("a", "price"), false)
})

test("setCells doesn't change a readonly column", () => {
  const model = sheet()
  model.setCells([{ rowId: "a", key: "code", text: "Y" }])

  assert.equal(model.rows[0].code, "X1")
  assert.equal(model.canUndo, false)
})

test("setCells takes a value as it is, for an editor's value", () => {
  const model = sheet()
  model.setCells([{ rowId: "a", key: "price", value: 7 }])
  assert.equal(model.rows[0].price, 7)
})

test("setCells with rowId null adds one row at the end", () => {
  const model = sheet()
  model.setCells([
    { rowId: null, key: "question", text: "Four" },
    { rowId: null, key: "price", text: "4" }
  ])

  assert.equal(model.rows.length, 4)
  assert.deepEqual({ ...model.rows[3], id: undefined }, { id: undefined, question: "Four", price: 4 })
  assert.match(model.rows[3].id, /^r_[0-9a-z]{8}$/)

  model.undo()
  assert.equal(model.rows.length, 3)
  model.redo()
  assert.equal(model.rows[3].question, "Four")
})

test("setCells with rowId null and nothing typed adds no row", () => {
  const model = sheet()
  model.setCells([{ rowId: null, key: "question", text: "" }])
  assert.equal(model.rows.length, 3)
  assert.equal(model.canUndo, false)
})

test("setCells is one undoable step", () => {
  const model = sheet()
  model.setCells([
    { rowId: "a", key: "question", text: "Uno" },
    { rowId: "b", key: "price", text: "" }
  ])
  assert.equal(model.rows[0].question, "Uno")
  assert.equal(model.rows[1].price, undefined)

  model.undo()
  assert.equal(model.rows[0].question, "One")
  assert.equal(model.rows[1].price, 1)
  assert.equal(model.canUndo, false)
})

test("clear empties the range's editable cells as one step", () => {
  const model = sheet()
  model.clear({ top: 0, left: 0, bottom: 1, right: 2 })

  assert.deepEqual(model.rows.slice(0, 2).map((row) => [row.question, row.price, row.code]), [
    [undefined, undefined, "X1"],
    [undefined, undefined, "X2"]
  ])
  assert.equal(model.rows[2].question, "Three")

  model.undo()
  assert.equal(model.rows[0].question, "One")
  assert.equal(model.rows[1].price, 1)
})

test("paste parses each value for its column", () => {
  const model = sheet({ locale: "nl" })
  const result = model.paste({ row: 0, col: 0 }, [["Een", "3,5"], ["Twee", "abc"]])

  assert.deepEqual(result, { skipped: 0 })
  assert.equal(model.rows[0].question, "Een")
  assert.equal(model.rows[0].price, 3.5)
  assert.equal(model.rows[1].price, "abc")
  assert.equal(model.invalid("b", "price"), true)
})

test("paste past the last row adds rows", () => {
  const model = sheet()
  model.paste({ row: 2, col: 0 }, [["Three b"], ["Four"], ["Five"]])

  assert.equal(model.rows.length, 5)
  assert.deepEqual(model.rows.map((row) => row.question), ["One", "Two", "Three b", "Four", "Five"])
  assert.equal(new Set(ids(model)).size, 5)

  model.undo()
  assert.deepEqual(ids(model), ["a", "b", "c"])
  assert.equal(model.rows[2].question, "Three")
})

test("paste past the last column adds extra columns when allowed", () => {
  const model = sheet({ extraColumns: true })
  const result = model.paste({ row: 0, col: 1 }, [["5", "X", "note", "more"]])

  assert.deepEqual(result, { skipped: 1 })
  assert.deepEqual(model.columns.map((c) => c.key), ["question", "price", "code", "column_4", "column_5"])
  assert.deepEqual(model.columns.slice(3).map((c) => [c.label, c.type, c.extra]), [
    ["Column 4", "text", true],
    ["Column 5", "text", true]
  ])
  assert.equal(model.rows[0].price, 5)
  assert.equal(model.rows[0].code, "X1")
  assert.equal(model.rows[0].column_4, "note")
  assert.equal(model.rows[0].column_5, "more")

  model.undo()
  assert.equal(model.columns.length, 3)
  assert.equal(model.rows[0].price, 3)
  assert.equal(model.rows[0].column_4, undefined)
})

test("paste labels new columns with the given function", () => {
  const model = sheet({ extraColumns: true, columnLabel: (n) => `Kolom ${n}` })
  model.paste({ row: 0, col: 3 }, [["x"]])
  assert.equal(model.columns[3].label, "Kolom 4")
  assert.equal(model.columns[3].key, "kolom_4")
})

test("paste past the last column without extra columns skips what doesn't fit", () => {
  const model = sheet()
  const result = model.paste({ row: 1, col: 0 }, [["Two b", "9", "Y", "lost"], ["Three b", "8", "", "gone"]])

  assert.ok(result.skipped > 0)
  assert.equal(result.skipped, 3)
  assert.equal(model.columns.length, 3)
  assert.deepEqual(model.rows.map((row) => [row.question, row.price, row.code]), [
    ["One", 3, "X1"],
    ["Two b", 9, "X2"],
    ["Three b", 8, "X3"]
  ])
})

test("one value pasted over a range fills it", () => {
  const model = sheet({ extraColumns: true })
  model.addColumn(3, { label: "Note" })
  model.paste({ top: 0, left: 0, bottom: 2, right: 1 }, [["7"]])

  assert.deepEqual(model.rows.map((row) => [row.question, row.price]), [["7", 7], ["7", 7], ["7", 7]])
  assert.equal(model.columns.length, 4)

  model.undo()
  assert.deepEqual(model.rows.map((row) => [row.question, row.price]), [["One", 3], ["Two", 1], ["Three", 2]])
})

test("a paste is one undoable step", () => {
  const model = sheet({ extraColumns: true })
  model.paste({ row: 2, col: 2 }, [["a", "b", "c"], ["d", "e", "f"]])
  model.undo()

  assert.equal(model.canUndo, false)
  assert.deepEqual(model.toJSON(), sheet().toJSON())
})

test("insertRows adds empty rows at an index", () => {
  const model = sheet()
  const added = model.insertRows(1, 2)

  assert.equal(added.length, 2)
  assert.deepEqual(ids(model), ["a", ...added, "b", "c"])
  model.undo()
  assert.deepEqual(ids(model), ["a", "b", "c"])
  model.redo()
  assert.deepEqual(ids(model), ["a", ...added, "b", "c"])
})

test("deleteRows then undo restores the rows and their order", () => {
  const model = sheet()
  model.insertRows(3, 1)
  const before = model.rows.map((row) => ({ ...row }))

  model.deleteRows(["a", "c"])
  assert.equal(model.rows.length, 2)
  assert.equal(model.rows[0].id, "b")

  model.undo()
  assert.deepEqual(model.rows, before)
})

test("moveRows moves a block to where its first row ends up", () => {
  const model = new SheetModel({
    columns: COLUMNS,
    rows: ["a", "b", "c", "d", "e"].map((id) => ({ id, question: id }))
  })

  model.moveRows(["b", "c"], 3)
  assert.deepEqual(ids(model), ["a", "d", "e", "b", "c"])

  model.moveRows(["e", "a"], 0)
  assert.deepEqual(ids(model), ["a", "e", "d", "b", "c"])

  model.undo()
  assert.deepEqual(ids(model), ["a", "d", "e", "b", "c"])
  model.undo()
  assert.deepEqual(ids(model), ["a", "b", "c", "d", "e"])
})

test("sortBy reorders the rows, empty values last, and undoes", () => {
  const model = new SheetModel({
    columns: COLUMNS,
    rows: [
      { id: "a", question: "pear", price: 10 },
      { id: "b", question: "Apple" },
      { id: "c", question: "apple", price: 2 },
      { id: "d", question: "banana", price: 9 }
    ],
    locale: "en"
  })

  model.sortBy("price", "asc")
  assert.deepEqual(ids(model), ["c", "d", "a", "b"])

  model.sortBy("price", "desc")
  assert.deepEqual(ids(model), ["a", "d", "c", "b"])

  model.sortBy("question", "asc")
  assert.deepEqual(model.rows.map((row) => row.question.toLowerCase()), ["apple", "apple", "banana", "pear"])

  model.undo()
  model.undo()
  model.undo()
  assert.deepEqual(ids(model), ["a", "b", "c", "d"])
})

test("sortBy is stable and puts dates in order", () => {
  const model = new SheetModel({
    columns: [{ key: "day", label: "Day", type: "date" }, { key: "n", label: "N", type: "text" }],
    rows: [
      { id: "a", day: "2026-03-01" },
      { id: "b" },
      { id: "c", day: "2025-12-31" },
      { id: "d", day: "2026-03-01" }
    ]
  })

  model.sortBy("day", "asc")
  assert.deepEqual(ids(model), ["c", "a", "d", "b"])
  model.sortBy("day", "desc")
  assert.deepEqual(ids(model), ["a", "d", "c", "b"])
})

test("addColumn makes a key from the label, unique, and kept on rename", () => {
  const model = sheet({ extraColumns: true })

  assert.equal(model.addColumn(3, { label: "Total (€) " }), "total")
  assert.equal(model.addColumn(4, { label: "Total" }), "total_2")
  assert.equal(model.addColumn(0, { label: "Één" }), "een")
  assert.equal(model.addColumn(0, { label: "id" }), "id_2")
  assert.equal(model.addColumn(0, { label: "Price" }), "price_2")
  assert.equal(model.addColumn(0, { label: "?" }), "column")

  model.renameColumn("total", "Sum")
  assert.equal(column(model, "total").label, "Sum")
  assert.equal(model.columns[model.columns.length - 2].key, "total")
})

test("addColumn without a label uses the next column label", () => {
  const model = sheet({ extraColumns: true })
  const key = model.addColumn(1, {})
  assert.equal(key, "column_4")
  assert.deepEqual(model.columns[1], { key: "column_4", label: "Column 4", type: "text", extra: true })
})

test("addColumn needs extra columns and one of the extra types", () => {
  assert.throws(() => sheet().addColumn(0, { label: "Note" }))
  assert.throws(() => sheet({ extraColumns: true }).addColumn(0, { label: "Note", type: "number" }))

  const model = sheet({ extraColumns: true, extraTypes: ["text", "number"] })
  model.addColumn(0, { label: "Amount", type: "number" })
  assert.equal(model.columns[0].type, "number")
})

test("known columns can't be deleted, renamed or retyped", () => {
  const model = sheet({ extraColumns: true, extraTypes: ["text", "number"] })

  assert.throws(() => model.deleteColumn("question"))
  assert.throws(() => model.renameColumn("question", "Q"))
  assert.throws(() => model.retypeColumn("question", "number"))
  assert.throws(() => model.deleteColumn("nope"))
  assert.equal(model.canUndo, false)
})

test("deleteColumn of an extra column then undo restores the column, its place and its values", () => {
  const model = new SheetModel({
    columns: [...COLUMNS, { key: "note", label: "Note", type: "text", extra: true }],
    rows: [{ id: "a", question: "One", note: "first" }, { id: "b", question: "Two" }, { id: "c", note: "third" }],
    extraColumns: true
  })
  model.moveColumn("note", 1)
  const before = model.toJSON()

  model.deleteColumn("note")
  assert.equal(model.columnIndex("note"), -1)
  assert.deepEqual(model.toJSON().rows[0], { id: "a", question: "One", price: null, code: null })
  // Row c had only a note: it's empty now, left out at the end
  assert.equal(model.toJSON().rows.length, 2)

  model.undo()
  assert.deepEqual(model.toJSON(), before)
  assert.equal(model.columnIndex("note"), 1)
})

test("retypeColumn keeps the values, marking those that don't fit, and undoes", () => {
  const model = new SheetModel({
    columns: [{ key: "amount", label: "Amount", type: "text", extra: true }],
    rows: [{ id: "a", amount: "3,5" }, { id: "b", amount: "lots" }],
    extraColumns: true,
    extraTypes: ["text", "number"],
    locale: "nl"
  })

  assert.throws(() => model.retypeColumn("amount", "date"))

  model.retypeColumn("amount", "number")
  assert.equal(model.columns[0].type, "number")
  assert.equal(model.rows[0].amount, 3.5)
  assert.equal(model.rows[1].amount, "lots")
  assert.equal(model.invalid("a", "amount"), false)
  assert.equal(model.invalid("b", "amount"), true)

  model.undo()
  assert.equal(model.columns[0].type, "text")
  assert.equal(model.rows[0].amount, "3,5")
  assert.equal(model.invalid("b", "amount"), false)
})

test("moveColumn moves a known column too", () => {
  const model = sheet()
  model.moveColumn("code", 0)
  assert.deepEqual(model.columns.map((c) => c.key), ["code", "question", "price"])
  model.undo()
  assert.deepEqual(model.columns.map((c) => c.key), ["question", "price", "code"])
})

test("toJSON leaves out empty trailing rows, marks extra columns, columns in their order", () => {
  const model = new SheetModel({
    columns: [...COLUMNS, { key: "note", label: "Note", type: "text", extra: true }],
    rows: [{ id: "a", question: "One", price: 3 }, { id: "b" }, { id: "c", note: "x" }, { id: "d" }, { id: "e", question: "" }],
    extraColumns: true
  })
  model.moveColumn("note", 0)

  assert.deepEqual(model.toJSON(), {
    columns: [
      { key: "note", label: "Note", type: "text", extra: true },
      { key: "question", label: "Question", type: "text" },
      { key: "price", label: "Price", type: "number" },
      { key: "code", label: "Code", type: "text" }
    ],
    rows: [
      { id: "a", note: null, question: "One", price: 3, code: null },
      { id: "b", note: null, question: null, price: null, code: null },
      { id: "c", note: "x", question: null, price: null, code: null }
    ]
  })
})

test("redo after undo reapplies", () => {
  const model = sheet()
  model.setCells([{ rowId: "a", key: "question", text: "Uno" }])
  model.deleteRows(["b"])

  model.undo()
  model.undo()
  assert.equal(model.canRedo, true)

  model.redo()
  assert.equal(model.rows[0].question, "Uno")
  assert.equal(model.rows.length, 3)
  model.redo()
  assert.deepEqual(ids(model), ["a", "c"])
  assert.equal(model.canRedo, false)
})

test("a change after undo clears the redo stack", () => {
  const model = sheet()
  model.setCells([{ rowId: "a", key: "question", text: "Uno" }])
  model.undo()
  model.setCells([{ rowId: "b", key: "question", text: "Dos" }])

  assert.equal(model.canRedo, false)
  model.redo()
  assert.equal(model.rows[0].question, "One")
})

test("undo and redo with nothing to do change nothing", () => {
  const model = sheet()
  model.undo()
  model.redo()
  assert.deepEqual(ids(model), ["a", "b", "c"])
})

test("onChange is called after each operation, undo and redo", () => {
  const model = sheet()
  let calls = 0
  const stop = model.onChange(() => { calls++ })

  model.setCells([{ rowId: "a", key: "question", text: "Uno" }])
  model.undo()
  model.redo()
  model.undo()
  model.undo()
  assert.equal(calls, 4)

  stop()
  model.redo()
  assert.equal(calls, 4)
})

test("onChange is told the rows a change touched, null when it may be any (a column's)", () => {
  const model = sheet({ extraColumns: true })
  const told = []
  model.onChange((change) => told.push(change.rowIds))

  model.setCells([{ rowId: "b", key: "question", text: "Deux" }, { rowId: "c", key: "price", text: "9" }])
  assert.deepEqual(told.pop().slice().sort(), ["b", "c"])
  model.undo()
  assert.deepEqual(told.pop().slice().sort(), ["b", "c"])
  model.clear({ top: 0, left: 0, bottom: 0, right: 1 })
  assert.deepEqual(told.pop(), ["a"])
  model.paste({ row: 2, col: 0 }, [["Pasted"]])
  assert.deepEqual(told.pop(), ["c"])

  model.deleteRows(["a", "c"])
  assert.deepEqual(told.pop().slice().sort(), ["a", "c"])
  model.undo()
  assert.deepEqual(told.pop().slice().sort(), ["a", "c"])
  model.insertRows(0)
  assert.deepEqual(told.pop(), [])
  model.moveRows(["b"], 0)
  assert.deepEqual(told.pop(), [])

  const key = model.addColumn(3, { label: "Note" })
  assert.equal(told.pop(), null)
  model.renameColumn(key, "Remark")
  assert.deepEqual(told.pop(), [])
  model.moveColumn(key, 0)
  assert.equal(told.pop(), null)
  model.deleteColumn(key)
  assert.equal(told.pop(), null)
  model.paste({ row: 0, col: 2 }, [["1", "added column"]])
  assert.equal(told.pop(), null)
})

test("a deleted column's key isn't given to a column added after it", () => {
  const model = new SheetModel({
    columns: [...COLUMNS, { key: "note", label: "Note", type: "text", extra: true }],
    rows: [{ id: "a", question: "One", note: "first" }],
    extraColumns: true
  })
  model.deleteColumn("note")
  const key = model.addColumn(3, { label: "Note" })

  assert.notEqual(key, "note")
  assert.equal(model.toJSON().rows[0][key], null)
  model.undo()
  model.undo()
  assert.equal(model.toJSON().rows[0].note, "first")
})

test("a row edited after a column was deleted, both undone, is no change", () => {
  const model = new SheetModel({
    columns: [...COLUMNS, { key: "note", label: "Note", type: "text", extra: true }],
    rows: [{ id: "a", question: "One", note: "first" }, { id: "b", question: "Two", note: "second" }],
    extraColumns: true
  })
  model.deleteColumn("note")
  model.setCells([{ rowId: "b", key: "question", text: "New" }])
  model.undo()
  model.undo()

  assert.deepEqual(model.changes(), { changed: {}, added: [], removed: [], order: null })
  assert.equal(model.toJSON().rows[1].note, "second")
})

test("deleteRows of rows here and there, undone, puts them back where they were", () => {
  const model = new SheetModel({ columns: COLUMNS, rows: "abcdefgh".split("").map((id) => ({ id, question: id })) })
  model.deleteRows(["h", "a", "d", "e", "nope"])
  assert.deepEqual(ids(model), ["b", "c", "f", "g"])
  assert.equal(model.rowIndex("f"), 2)

  model.undo()
  assert.deepEqual(ids(model), "abcdefgh".split(""))
  assert.equal(model.rowIndex("h"), 7)
  model.redo()
  assert.deepEqual(ids(model), ["b", "c", "f", "g"])
  assert.deepEqual(model.changes().removed, ["a", "d", "e", "h"])
})

test("rowIndex and columnIndex follow changes", () => {
  const model = sheet()
  assert.equal(model.rowIndex("c"), 2)
  model.deleteRows(["a"])
  assert.equal(model.rowIndex("c"), 1)
  assert.equal(model.rowIndex("a"), -1)
  model.moveColumn("question", 2)
  assert.equal(model.columnIndex("question"), 2)

  model.setCells([{ rowId: "c", key: "question", text: "Edited" }])
  model.setCells([{ rowId: null, key: "question", text: "Added" }])
  const added = model.rows[2].id
  assert.equal(model.rowIndex(added), 2)
  model.undo()
  assert.equal(model.rowIndex(added), -1)
  assert.equal(model.rowIndex("c"), 1)
})

test("sortBy compares numbers given as text by what they read as, in any locale's form", () => {
  const model = new SheetModel({
    columns: [{ key: "price", label: "Price", type: "number" }],
    rows: [{ id: "a", price: "10" }, { id: "b", price: 9 }, { id: "c", price: "abc" }, { id: "d", price: "2" }],
    locale: "nl_NL"
  })

  model.sortBy("price", "asc")
  assert.deepEqual(ids(model), ["d", "b", "a", "c"])
})

test("a range cleared twice, or cells set to what they were, add no step", () => {
  const model = sheet()
  model.setCells([{ rowId: "a", key: "question", text: "One" }])
  assert.equal(model.canUndo, false)

  model.clear({ top: 0, left: 1, bottom: 0, right: 1 })
  model.clear({ top: 0, left: 1, bottom: 0, right: 1 })
  model.undo()
  assert.equal(model.rows[0].price, 3)
  assert.equal(model.canUndo, false)
})

test("row ids are strings: a number given is kept as its string and found by it", () => {
  const model = new SheetModel({ columns: COLUMNS, rows: [{ id: 5, question: "Five" }, { id: "5", question: "Also five" }] })

  assert.equal(model.rows[0].id, "5")
  assert.match(model.rows[1].id, /^r_[0-9a-z]{8}$/)

  model.setCells([{ rowId: "5", key: "question", text: "Vijf" }])
  assert.equal(model.rows[0].question, "Vijf")
  assert.equal(model.rowIndex(5), 0)
  assert.equal(model.toJSON().rows[0].id, "5")
})

test("one value filled over a range passes over readonly cells without skipping them", () => {
  const model = sheet()
  const result = model.paste({ top: 0, left: 1, bottom: 1, right: 2 }, [["4"]])

  assert.deepEqual(result, { skipped: 0 })
  assert.deepEqual(model.rows.slice(0, 2).map((row) => [row.price, row.code]), [[4, "X1"], [4, "X2"]])
  assert.deepEqual(model.paste({ row: 0, col: 2 }, [["Y"]]), { skipped: 1 })
})

test("retyping a number column to text writes the numbers without grouping", () => {
  const model = new SheetModel({
    columns: [{ key: "amount", label: "Amount", type: "number", extra: true }],
    rows: [{ id: "a", amount: 1234.5 }, { id: "b", amount: 1000000 }],
    extraColumns: true,
    extraTypes: ["text", "number"],
    locale: "nl"
  })

  model.retypeColumn("amount", "text")
  assert.deepEqual(model.rows.map((row) => row.amount), ["1234,5", "1000000"])

  model.retypeColumn("amount", "number")
  assert.deepEqual(model.rows.map((row) => row.amount), [1234.5, 1000000])
})

test("extraTypes null means text only", () => {
  const model = sheet({ extraColumns: true, extraTypes: null })
  assert.deepEqual(model.extraTypes, ["text"])
  assert.equal(model.columns[model.columnIndex(model.addColumn(0, {}))].type, "text")
})

test("a parse option reads pasted and typed text for the columns it takes, refusing counts as skipped", () => {
  const model = new SheetModel({
    columns: [
      { key: "question", label: "Question", type: "text" },
      { key: "rating", label: "Rating", type: "stars" }
    ],
    rows: [{ id: "a", question: "One", rating: 4 }],
    // undefined: read as usual; null: refused; else {value}
    parse: (column, text) => {
      if (column.type !== "stars") return undefined
      return /^\d$/.test(text) ? { value: Number(text) } : null
    }
  })

  let result = model.paste({ row: 0, col: 0 }, [["Uno", "2"], ["Dos", "lots"]])
  assert.equal(result.skipped, 1)
  assert.deepEqual(model.rows.map((row) => [row.question, row.rating]), [["Uno", 2], ["Dos", undefined]])

  // One value over a range passes over refused cells without counting them, as over readonly ones
  result = model.paste({ top: 0, left: 1, bottom: 1, right: 1 }, [["many"]])
  assert.equal(result.skipped, 0)
  assert.equal(model.rows[0].rating, 2)

  // A row of only refused values below the last isn't added
  result = model.paste({ row: 2, col: 1 }, [["many"], ["more"]])
  assert.equal(result.skipped, 2)
  assert.equal(model.rows.length, 2)

  // Empty text clears without asking
  model.paste({ row: 0, col: 1 }, [[""]])
  assert.equal(model.rows[0].rating, undefined)

  model.setCells([{ rowId: "a", key: "rating", text: "5" }, { rowId: "a", key: "question", text: "Eins" }])
  assert.equal(model.rows[0].rating, 5)
  model.setCells([{ rowId: "a", key: "rating", text: "five" }])
  assert.equal(model.rows[0].rating, 5)
  assert.equal(model.rows[0].question, "Eins")
})

test("a locked option makes columns, or rows' cells, as readonly for setCells, clear and paste", () => {
  const model = new SheetModel({
    columns: [
      { key: "question", label: "Question", type: "text" },
      { key: "photo", label: "Photo", type: "image" }
    ],
    rows: [{ id: "a", question: "One", photo: "box.png" }, { id: "b", question: "Two", photo: "bag.png" }],
    // The photo column is locked, and row b's question (an edit waited for)
    locked: (column, row) => column.key === "photo" || (row !== undefined && row.id === "b" && column.key === "question")
  })

  model.clear({ top: 0, left: 0, bottom: 1, right: 1 })
  assert.deepEqual(model.rows.map((row) => [row.question, row.photo]), [[undefined, "box.png"], ["Two", "bag.png"]])

  model.setCells([{ rowId: "a", key: "photo", value: "crate.png" }, { rowId: "b", key: "question", text: "Deux" }])
  assert.equal(model.rows[0].photo, "box.png")
  assert.equal(model.rows[1].question, "Two")

  const result = model.paste({ row: 0, col: 0 }, [["Uno", "crate.png"], ["Dos", ""]])
  assert.equal(result.skipped, 2)
  assert.deepEqual(model.rows.map((row) => [row.question, row.photo]), [["Uno", "box.png"], ["Two", "bag.png"]])

  // A fill passes over them without counting
  assert.equal(model.paste({ top: 0, left: 0, bottom: 1, right: 1 }, [["x"]]).skipped, 0)
  assert.deepEqual(model.rows.map((row) => [row.question, row.photo]), [["x", "box.png"], ["Two", "bag.png"]])
})

test("a sheet with extra columns and none given starts with one extra column, not an undoable step", () => {
  const model = new SheetModel({ columns: [], rows: [], extraColumns: true, extraTypes: ["text", "number"], columnLabel: (n) => "Kolom " + n })
  assert.deepEqual(model.columns, [{ key: "kolom_1", label: "Kolom 1", type: "text", extra: true }])
  assert.equal(model.canUndo, false)

  model.renameColumn("kolom_1", "Vraag")
  model.addColumn(1)
  assert.deepEqual(model.columns.map((column) => column.label), ["Vraag", "Kolom 2"])
})

test("a sheet without extra columns and none given stays without columns", () => {
  assert.deepEqual(new SheetModel({ columns: [] }).columns, [])
})

test("the last column can't be deleted", () => {
  const model = new SheetModel({ columns: [], extraColumns: true })
  assert.throws(() => model.deleteColumn("column_1"), /last column/)
  assert.equal(model.columns.length, 1)
  assert.equal(model.canUndo, false)
})

test("a column's hint and className are kept on it, and left out of toJSON, columnsJSON and changes", () => {
  const model = new SheetModel({
    columns: [{ key: "question", label: "Question", type: "text", hint: "Asked first", className: "shouty" }],
    rows: [{ id: "a", question: "One" }]
  })
  model.setCells([{ rowId: "a", key: "question", text: "Two" }])

  assert.equal(column(model, "question").hint, "Asked first")
  assert.equal(column(model, "question").className, "shouty")
  const expected = [{ key: "question", label: "Question", type: "text" }]
  assert.deepEqual(model.toJSON().columns, expected)
  assert.deepEqual(model.columnsJSON(), expected)
  assert.deepEqual(Object.keys(model.changes()).sort(), ["added", "changed", "order", "removed"])
})

test("setColumn sets a column's hint and className, known columns too, outside the undo", () => {
  const model = sheet()
  let notified = 0
  model.onChange(() => notified++)

  model.setColumn("question", { hint: "Asked first", className: "shouty" })
  assert.equal(column(model, "question").hint, "Asked first")
  assert.equal(column(model, "question").className, "shouty")

  model.setColumn("question", { className: null })
  assert.equal(column(model, "question").hint, "Asked first")
  assert.equal(column(model, "question").className, undefined)

  assert.equal(model.canUndo, false)
  assert.equal(notified, 0)
  assert.throws(() => model.setColumn("nope", { hint: "x" }), /No column nope/)
  assert.deepEqual(model.columnsJSON()[0], { key: "question", label: "Question", type: "text" })
})

test("appendRows adds given rows at the end, as fromCompact reads them", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"]] })
  const version = model.rowsVersion

  assert.equal(model.appendRows([["b", "Two", null, "X2"], [7, "Three", 2, null]]), 2)
  assert.deepEqual(ids(model), ["a", "b", "7"])
  assert.deepEqual(model.rows[1], { id: "b", question: "Two", code: "X2" })
  assert.equal(model.rowIndex("7"), 2)
  assert.notEqual(model.rowsVersion, version)
  assert.deepEqual(model.changes(), { changed: {}, added: [], removed: [], order: null })
})

test("rows appended count as given: an edit is changed, a delete removed", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"]] })
  model.appendRows([["b", "Two", 1, "X2"], ["c", "Three", 2, "X3"]])

  model.setCells([{ rowId: "b", key: "question", text: "Twee" }])
  model.deleteRows(["c"])
  const changes = model.changes()

  assert.deepEqual(Object.keys(changes.changed), ["b"])
  assert.equal(changes.changed.b.question, "Twee")
  assert.deepEqual(changes.removed, ["c"])
  assert.deepEqual(changes.added, [])
  assert.equal(changes.order, null)
})

test("appending isn't undone; an edit made before it is", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"]] })
  model.setCells([{ rowId: "a", key: "question", text: "Een" }])
  model.appendRows([["b", "Two", 1, "X2"]])

  model.undo()
  assert.deepEqual(ids(model), ["a", "b"])
  assert.equal(model.rows[0].question, "One")
  assert.equal(model.canUndo, false)
})

test("a row inserted before an append stays where it was, added after the row before it", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"]] })
  const [id] = model.insertRows(1)
  model.setCells([{ rowId: id, key: "question", text: "New" }])
  model.appendRows([["b", "Two", 1, "X2"]])

  assert.deepEqual(ids(model), ["a", id, "b"])
  const changes = model.changes()
  assert.deepEqual(changes.added.map((row) => [row.question, row.after]), [["New", "a"]])
  assert.equal(changes.order, null)
})

test("appendRows throws on a row of the wrong length, appending none of them", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"]] })

  assert.throws(() => model.appendRows([["b", "Two", 1, "X2"], ["c", "Three"]]), /row 2 has 2 values/)
  assert.deepEqual(ids(model), ["a"])
})

test("an appended row with an id already there gets a new one", () => {
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: [["a", "One", 3, "X1"]] })
  model.appendRows([["a", "Again", 1, null]])

  assert.equal(model.rows[0].id, "a")
  assert.match(model.rows[1].id, /^r_[0-9a-z]{8}$/)
})

test("400 appends of 1,000 rows to a 1,000-row model take under 2 s", () => {
  const line = (from) => Array.from({ length: 1000 }, (_, i) => [String(from + i), `Question ${from + i}`, from + i, null])
  const model = SheetModel.fromCompact({ columns: COLUMNS, rows: line(0) })
  model.rowIndex("0")

  const start = performance.now()
  for (let n = 1; n <= 400; n++) {
    model.appendRows(line(n * 1000))
    model.rowIndex(String(n * 1000))
  }
  const took = performance.now() - start

  assert.equal(model.rows.length, 401000)
  assert.ok(took < 2000, `took ${took} ms`)
})
