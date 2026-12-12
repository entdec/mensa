// The sheet's state: its columns and rows, changed only through operations
// that can be undone and redone. No DOM, so it can be tested in Node.
//
// Every operation is prepared first (checked, its values worked out) and then
// pushed as a command whose apply and revert only move what was prepared, so
// redo and undo always reach the same state. One user action is one command.
import { parseValue, formatValue, BUILT_IN_TYPES } from "mensa/sheet/values"

const CHECKED_TYPES = ["number", "date", "boolean", "choice"]

function isEmpty (value) {
  return value === undefined || value === null || value === ""
}

function setValue (row, key, value) {
  if (value === undefined) delete row[key]
  else row[key] = value
}

function sameValue (a, b) {
  return a === b || (isEmpty(a) && isEmpty(b))
}

function randomId () {
  const bytes = new Uint8Array(8)
  if (globalThis.crypto && globalThis.crypto.getRandomValues) globalThis.crypto.getRandomValues(bytes)
  else for (let i = 0; i < bytes.length; i++) bytes[i] = Math.floor(Math.random() * 256)

  return "r_" + Array.from(bytes, (byte) => (byte % 36).toString(36)).join("")
}

// Whether a stored value fits its column's type. Values of types the sheet
// doesn't know (an app's editor) always do.
function fits (column, value, locale) {
  if (isEmpty(value) || !CHECKED_TYPES.includes(column.type)) return true
  if (typeof value === "string") return parseValue(column.type, value, locale, column).valid

  switch (column.type) {
    case "number": return typeof value === "number" && Number.isFinite(value)
    case "boolean": return typeof value === "boolean"
    case "choice": return (column.options || []).some((option) => option.value === value)
    default: return false
  }
}

function keyFrom (label) {
  return String(label || "")
    .normalize("NFD")
    .replace(/[̀-ͯ]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "_")
    .replace(/^_+|_+$/g, "")
}

export class SheetModel {
  // parse(column, text), when given, reads a non-empty text typed or pasted into a column before the
  // built-in types do: undefined leaves it to them, null refuses it (a paste counts it as skipped), else it
  // returns {value}. Apps' editors read what's pasted through it. locked(column, row), when given, makes
  // cells as readonly ones for setCells, clear and paste: a whole column when it's true without a row (row
  // undefined), else the row's cell.
  constructor ({ columns = [], rows = [], extraColumns = false, extraTypes = ["text"], locale = "en", columnLabel, parse, locked } = {}) {
    this.extraColumns = !!extraColumns
    this.parseHook = parse
    this.lockedHook = locked
    this.extraTypes = (extraTypes || ["text"]).map(String)
    this.locale = locale
    this.columnLabel = columnLabel || ((n) => "Column " + n)

    // Keys of deleted columns: their values stay in the rows (for undo, unseen as no column has the key), so
    // no column added later gets one.
    this._deletedKeys = new Set()
    this._columns = columns.map((column) => ({ ...column }))
    // A sheet of only the user's columns starts with one, to rename and add to: a sheet has at least one column.
    if (this.extraColumns && this._columns.length === 0) {
      const label = this.columnLabel(1)
      this._columns.push({ key: this._uniqueKey(keyFrom(label), []), label, type: this._defaultExtraType(), extra: true })
    }
    this._rows = []
    // The given rows' ids and order, and their values as given, copied when a row is first changed: what
    // changes() compares with.
    this._given = new Set()
    this._originals = new Map()
    // Ids of given rows deleted now, kept by deleteRows and its undo.
    this._removed = new Set()
    this._givenOrder = []
    this._addGiven(rows)

    this._undo = []
    this._redo = []
    this._listeners = []
    // Bumped whenever rows are added, removed or reordered (not on cell edits), for what keeps rows by index.
    this._rowsVersion = 0
    this._invalidate()
  }

  // A model of rows given as arrays, [id, ...values] in the order of columns, as a server sends many rows.
  // A row of another length throws: its values would be in the wrong columns.
  static fromCompact ({ columns = [], rows = [], ...options } = {}) {
    const model = new SheetModel({ columns, rows: compactRows(rows, columns), ...options })
    // The keys rows are given in, for rows appended later: the columns as given, whatever they become
    model._compactKeys = columns.map((column) => column.key)
    return model
  }

  // Appends rows given as fromCompact takes them ([id, ...values] in the order of the columns the model was
  // made with), as rows given: not an operation (not undone, nothing to tell), their changes tracked as for the
  // rows given at first. A row of another length throws, appending none. Returns how many were appended.
  appendRows (rows) {
    const keys = this._compactKeys || this._columns.map((column) => column.key)
    const objects = compactRows(rows, keys.map((key) => ({ key })))
    const from = this._rows.length
    this._addGiven(objects)
    // The row index grows with the rows rather than being made again
    if (this._rowIndexes) for (let i = from; i < this._rows.length; i++) this._rowIndexes.set(this._rows[i].id, i)
    this._rowsVersion++
    return objects.length
  }

  // The current columns and rows, in order. Read them, don't change them:
  // changes go through the operations below.
  get columns () { return this._columns }
  get rows () { return this._rows }
  get canUndo () { return this._undo.length > 0 }
  get canRedo () { return this._redo.length > 0 }
  get rowsVersion () { return this._rowsVersion }

  rowIndex (rowId) {
    if (!this._rowIndexes) this._rowIndexes = new Map(this._rows.map((row, index) => [row.id, index]))
    const index = this._rowIndexes.get(String(rowId))
    return index === undefined ? -1 : index
  }

  columnIndex (key) {
    if (!this._columnIndexes) this._columnIndexes = new Map(this._columns.map((column, index) => [column.key, index]))
    const index = this._columnIndexes.get(key)
    return index === undefined ? -1 : index
  }

  invalid (rowId, key) {
    const row = this._rows[this.rowIndex(rowId)]
    const column = this._columns[this.columnIndex(key)]
    if (!row || !column) return false

    const value = row[key]
    if (isEmpty(value)) return !!column.required && this._columns.some((c) => !isEmpty(row[c.key]))
    return !fits(column, value, this.locale)
  }

  // The callback is called after every change with {rowIds}: the ids of the rows whose values the change
  // set or that it removed or put back (none for rows added, moved or sorted), or null when it may have changed
  // any row's (a column added, moved, retyped or deleted).
  onChange (callback) {
    this._listeners.push(callback)
    return () => { this._listeners = this._listeners.filter((listener) => listener !== callback) }
  }

  // Cells

  // Each change is {rowId, key, text} (parsed for the column) or {rowId, key, value} (kept as given, an
  // editor's value). Readonly and locked cells, unknown rows and keys are skipped. Changes with rowId null go
  // into one new row, added only when one of them has a value: at the end, or before the row at addAt.
  setCells (changes, { addAt } = {}) {
    const newRow = { id: this._newId() }
    const edits = new Edits()

    for (const change of changes) {
      const column = this._columns[this.columnIndex(change.key)]
      if (!column) continue

      const isNew = change.rowId === null || change.rowId === undefined
      const row = isNew ? newRow : this._rows[this.rowIndex(change.rowId)]
      if (!row || this._locked(column, isNew ? undefined : row)) continue

      if ("value" in change && !("text" in change)) {
        edits.set(row, column.key, change.value)
        continue
      }
      const read = this._read(column, change.text)
      if (read) edits.set(row, column.key, read.value)
    }

    const addedRows = edits.hasValueIn(newRow) ? [newRow] : []
    edits.drop(newRow, addedRows.length === 0)
    this._change({ addedRows, edits, at: addAt })
  }

  // Empties the editable cells of a range {top, left, bottom, right}. Its rows are counted in rows, when given:
  // the rows shown, {length, modelIndex(index)} (a SheetView), else the model's.
  clear (range, { rows } = {}) {
    const edits = new Edits()
    const bottom = Math.min(range.bottom, (rows ? rows.length : this._rows.length) - 1)
    const right = Math.min(range.right, this._columns.length - 1)

    for (let r = Math.max(range.top, 0); r <= bottom; r++) {
      const row = this._rowAt(r, rows)
      for (let c = Math.max(range.left, 0); c <= right; c++) {
        const column = this._columns[c]
        if (!this._locked(column, row)) edits.set(row, column.key, undefined)
      }
    }
    this._change({ edits })
  }

  // Pastes a grid of texts from {row, col}, or into a range {top, left, bottom, right}: one value fills the
  // range. The row may be the one below the last. Rows are added past the last, columns past the last when
  // extra columns are allowed. Returns the number of values that couldn't be pasted (into a readonly column,
  // past the last column, or refused by the parse option). With rows (as for clear) the range's rows are the
  // rows shown, and rows are added after the last of them.
  paste (at, grid, { rows } = {}) {
    const range = "top" in at ? at : { top: at.row, left: at.col, bottom: at.row, right: at.col }
    // A fill passes over readonly cells without counting them: only a pasted grid's values are skipped.
    const fill = grid.length === 1 && grid[0].length === 1 && (range.bottom > range.top || range.right > range.left)
    if (fill) {
      const height = Math.max(range.bottom - range.top + 1, 1)
      const width = Math.max(range.right - range.left + 1, 1)
      grid = Array.from({ length: height }, () => Array(width).fill(grid[0][0]))
    }

    const width = grid.reduce((max, cells) => Math.max(max, cells.length), 0)
    const filled = (j) => grid.some((cells) => !isEmpty(cells[j]))
    const lastFilled = (() => { for (let j = width - 1; j >= 0; j--) if (filled(j)) return j; return -1 })()

    let skipped = 0
    const addedColumns = []
    const targets = []
    const labels = this._columns.map((column) => column.label)
    const keys = this._columns.map((column) => column.key)
    for (let j = 0; j < width; j++) {
      const index = range.left + j
      let column = this._columns[index]
      if (!column && this.extraColumns && j <= lastFilled) {
        const label = this._nextLabel(labels, this._columns.length + addedColumns.length + 1)
        column = { key: this._uniqueKey(keyFrom(label), keys), label, type: this._defaultExtraType(), extra: true }
        labels.push(label)
        keys.push(column.key)
        addedColumns.push({ column, index: this._columns.length + addedColumns.length })
      }

      if (!column || this._locked(column)) {
        if (!(fill && column)) skipped += grid.filter((cells) => !isEmpty(cells[j])).length
        targets.push(null)
      } else {
        targets.push(column)
      }
    }

    // Each text read for its column first: what's refused or locked is skipped (not counted in a fill), and
    // adds no row
    const reads = grid.map((cells, i) => cells.map((text, j) => {
      if (!targets[j]) return null
      const row = this._rowAt(range.top + i, rows)
      const read = row && this._locked(targets[j], row) ? null : this._read(targets[j], text)
      if (!read && !fill && !isEmpty(text)) skipped++
      return read
    }))
    let lastRow = -1
    reads.forEach((cells, i) => { if (cells.some((read, j) => read && !isEmpty(grid[i][j]))) lastRow = i })

    const addedRows = []
    const ids = new Set()
    const edits = new Edits()
    for (let i = 0; i < grid.length; i++) {
      let row = this._rowAt(range.top + i, rows)
      if (!row) {
        if (i > lastRow) break
        row = { id: this._newId(ids) }
        ids.add(row.id)
        addedRows.push(row)
      }

      reads[i].forEach((read, j) => { if (read) edits.set(row, targets[j].key, read.value) })
    }

    const shown = rows ? rows.length : this._rows.length
    const addAt = shown === 0 ? this._rows.length : rows ? rows.modelIndex(shown - 1) + 1 : this._rows.length
    this._change({ addedColumns, addedRows, edits, at: addAt })
    return { skipped }
  }

  // Rows

  // Adds count empty rows before index; returns their ids.
  insertRows (index, count = 1) {
    index = clamp(index, 0, this._rows.length)
    const ids = new Set()
    const added = Array.from({ length: count }, () => {
      const row = { id: this._newId(ids) }
      ids.add(row.id)
      return row
    })
    if (added.length === 0) return []

    this._execute({
      movesRows: true,
      rowIds: [],
      apply: () => this._rows.splice(index, 0, ...added),
      revert: () => this._rows.splice(index, added.length)
    })
    return added.map((row) => row.id)
  }

  // In one pass over the rows either way, however many: removed by their ids, put back at their places.
  deleteRows (rowIds) {
    const indexes = [...new Set(rowIds)].map((id) => this.rowIndex(id)).filter((index) => index >= 0).sort((a, b) => a - b)
    if (indexes.length === 0) return

    const removed = indexes.map((index) => ({ index, row: this._rows[index] }))
    const ids = new Set(removed.map(({ row }) => row.id))
    this._execute({
      movesRows: true,
      rowIds: [...ids],
      apply: () => {
        const rows = this._rows
        let kept = 0
        for (let i = 0; i < rows.length; i++) if (!ids.has(rows[i].id)) rows[kept++] = rows[i]
        rows.length = kept
        for (const { row } of removed) if (this._given.has(row.id)) this._removed.add(row.id)
      },
      revert: () => {
        // From the end: each row read is before the place it's written to
        const rows = this._rows
        let from = rows.length - 1
        let next = removed.length - 1
        rows.length += removed.length
        for (let to = rows.length - 1; to >= 0 && next >= 0; to--) {
          if (removed[next].index === to) rows[to] = removed[next--].row
          else rows[to] = rows[from--]
        }
        for (const { row } of removed) this._removed.delete(row.id)
      }
    })
  }

  // Moves the rows, in their current order, as one block that then starts at toIndex.
  moveRows (rowIds, toIndex) {
    const moving = new Set(rowIds)
    const block = this._rows.filter((row) => moving.has(row.id))
    if (block.length === 0) return

    const rest = this._rows.filter((row) => !moving.has(row.id))
    const at = clamp(toIndex, 0, rest.length)
    this._reorder([...rest.slice(0, at), ...block, ...rest.slice(at)])
  }

  // Sorts the rows themselves by a column, "asc" or "desc"; empty values last either way, values that don't
  // fit the column's type after the others. Rows that compare equal keep their order.
  sortBy (key, direction = "asc") {
    const column = this._columns[this.columnIndex(key)]
    if (!column) throw new Error(`No column ${key}`)

    const sign = direction === "desc" ? -1 : 1
    const collator = collatorFor(this.locale)
    const labels = new Map((column.options || []).map((option) => [option.value, String(option.label)]))
    const rank = (value) => isEmpty(value) ? 2 : (fits(column, value, this.locale) && typeof value !== "object" ? 0 : 1)

    // A value given as a string that fits (a number as text) is compared as what it reads as.
    const read = (value) => typeof value === "string" && column.type !== "choice" && CHECKED_TYPES.includes(column.type)
      ? parseValue(column.type, value, this.locale, column).value
      : value
    const compareValues = (a, b) => {
      a = read(a)
      b = read(b)
      if (column.type === "number" || column.type === "boolean") return Number(a) - Number(b)
      if (column.type === "date") return a < b ? -1 : a > b ? 1 : 0
      if (column.type === "choice") return collator.compare(labels.get(a) ?? String(a), labels.get(b) ?? String(b))
      return collator.compare(String(a), String(b))
    }

    const sorted = this._rows.slice().sort((rowA, rowB) => {
      const a = rowA[key]
      const b = rowB[key]
      const rankA = rank(a)
      const rankB = rank(b)
      if (rankA !== rankB) return rankA - rankB
      if (rankA === 2) return 0
      if (rankA === 1) return sign * collator.compare(String(a), String(b))
      return sign * compareValues(a, b)
    })
    this._reorder(sorted)
  }

  // Columns

  // Adds an extra column before index; its key is made from its label. Returns the key.
  addColumn (index, { label, type } = {}) {
    if (!this.extraColumns) throw new Error("This sheet has no extra columns")
    type = type || this._defaultExtraType()
    this._checkExtraType(type)

    label = isEmpty(label) ? "" : String(label).trim()
    if (label === "") label = this._nextLabel(this._columns.map((c) => c.label), this._columns.length + 1)
    const column = { key: this._uniqueKey(keyFrom(label), this._columns.map((c) => c.key)), label, type, extra: true }
    index = clamp(index, 0, this._columns.length)

    this._execute({
      apply: () => this._columns.splice(index, 0, column),
      revert: () => this._columns.splice(index, 1)
    })
    return column.key
  }

  renameColumn (key, label) {
    const column = this._extraColumn(key)
    const after = isEmpty(label) ? "" : String(label).trim()
    if (after === "") throw new Error("A column needs a label")

    const before = column.label
    if (before === after) return
    this._execute({ rowIds: [], apply: () => { column.label = after }, revert: () => { column.label = before } })
  }

  // Changes an extra column's type, reading each value again as the text it showed: what doesn't fit the new
  // type is kept as that text and marked. A value of an app editor's type is kept as it is.
  retypeColumn (key, type) {
    const column = this._extraColumn(key)
    this._checkExtraType(type)
    const before = column.type
    if (before === type) return

    const convert = BUILT_IN_TYPES.includes(before) && BUILT_IN_TYPES.includes(type)
    const changed = []
    for (const row of this._rows) {
      const value = row[key]
      if (!convert || isEmpty(value) || typeof value === "object") continue

      const text = before === "number" && typeof value === "number"
        ? plainNumber(value, this.locale)
        : formatValue(before, value, this.locale, column)
      const after = this._parse({ ...column, type }, text)
      if (after !== value) changed.push({ row, before: value, after })
    }

    this._execute({
      apply: () => {
        column.type = type
        for (const change of changed) this._set(change.row, key, change.after)
      },
      revert: () => {
        column.type = before
        for (const change of changed) this._set(change.row, key, change.before)
      }
    })
  }

  // Sets a column's hint (its header's title) and className (on its header and cells), known columns too:
  // what's given is set, null or "" clears it. How a column looks, not its data: not in the undo, not a change.
  setColumn (key, { hint, className } = {}) {
    const column = this._columns[this.columnIndex(key)]
    if (!column) throw new Error(`No column ${key}`)

    const set = (name, value) => { if (isEmpty(value)) delete column[name]; else column[name] = String(value) }
    if (hint !== undefined) set("hint", hint)
    if (className !== undefined) set("className", className)
  }

  // Moves a column (known ones too) so it ends up at toIndex.
  moveColumn (key, toIndex) {
    const from = this.columnIndex(key)
    if (from < 0) throw new Error(`No column ${key}`)
    const to = clamp(toIndex, 0, this._columns.length - 1)
    if (from === to) return

    const move = (a, b) => { const [column] = this._columns.splice(a, 1); this._columns.splice(b, 0, column) }
    this._execute({ apply: () => move(from, to), revert: () => move(to, from) })
  }

  // The column's values are left in the rows, where nothing reads them (rows are read by the columns), for
  // undo to show again: a deleted column's values are never a change, and its key isn't used again.
  deleteColumn (key) {
    const column = this._extraColumn(key)
    if (this._columns.length === 1) throw new Error("The last column can't be deleted")
    const index = this.columnIndex(key)
    this._deletedKeys.add(key)

    this._execute({
      apply: () => this._columns.splice(index, 1),
      revert: () => this._columns.splice(index, 0, column)
    })
  }

  // Undo and redo

  undo () {
    const command = this._undo.pop()
    if (!command) return
    command.revert()
    this._redo.push(command)
    this._changed(command)
  }

  redo () {
    const command = this._redo.pop()
    if (!command) return
    command.apply()
    this._undo.push(command)
    this._changed(command)
  }

  // The sheet as the hidden input holds it: columns in their order, rows without the empty ones at the end.
  toJSON () {
    const columns = this.columnsJSON()

    let last = this._rows.length - 1
    while (last >= 0 && this._columns.every((column) => isEmpty(this._rows[last][column.key]))) last--

    const rows = this._rows.slice(0, last + 1).map((row) => this._rowJSON(row))
    return { columns, rows }
  }

  // The columns as toJSON writes them.
  columnsJSON () {
    return this._columns.map((column) => {
      const json = { key: column.key, label: column.label, type: column.type }
      if (column.extra) json.extra = true
      return json
    })
  }

  // What changed since the rows were given, rows as toJSON writes them: given rows changed (by id), rows added
  // (each with the id of the row before it, null at the top), ids of given rows removed, and the given rows'
  // ids in their new order when they were moved (else null). Rows added and deleted again are in neither.
  changes () {
    const changed = {}
    const added = []
    const order = []
    // Rows are walked once: no index is built, and rows are compared where they stand.
    let before = null
    for (const row of this._rows) {
      const original = this._originals.get(row.id)
      if (original) {
        order.push(row.id)
        if (this._columns.some((column) => !sameValue(row[column.key], original[column.key]))) {
          changed[row.id] = this._rowJSON(row)
        }
        before = row.id
      } else if (this._given.has(row.id)) {
        order.push(row.id)
        before = row.id
      } else if (this._columns.some((column) => !isEmpty(row[column.key]))) {
        added.push({ ...this._rowJSON(row), after: before })
        before = row.id
      }
    }

    // Moved when the rows here aren't the given rows (less the removed) in their given order.
    const given = this._givenOrder
    const gone = this._removed
    let moved = false
    let i = 0
    for (let j = 0; j < order.length && !moved; j++, i++) {
      while (i < given.length && given[i] !== order[j] && gone.has(given[i])) i++
      if (given[i] !== order[j]) moved = true
    }
    const removed = gone.size === 0 ? [] : given.filter((id) => gone.has(id))
    return { changed, added, removed, order: moved ? order : null }
  }

  // Internals

  // Rows given (at first, or appended) added at the end: ids are strings (one given as a number is kept as its
  // string), a row without one or with one taken gets a new one.
  _addGiven (rows) {
    for (const given of rows) {
      const row = { ...given }
      row.id = isEmpty(row.id) || this._given.has(String(row.id)) ? this._newId(this._given) : String(row.id)
      this._given.add(row.id)
      this._givenOrder.push(row.id)
      this._rows.push(row)
    }
  }

  _rowJSON (row) {
    const json = { id: row.id }
    for (const column of this._columns) json[column.key] = isEmpty(row[column.key]) ? null : row[column.key]
    return json
  }

  _parse (column, text) {
    const { value } = parseValue(column.type, text, this.locale, column)
    return value === null ? undefined : value
  }

  // Whether a column (without a row) or a row's cell can't be changed.
  _locked (column, row) {
    return !!column.readonly || !!(this.lockedHook && this.lockedHook(column, row))
  }

  // A text typed or pasted as {value}, or null when the parse option refuses it.
  _read (column, text) {
    if (this.parseHook && !isEmpty(text) && String(text).trim() !== "") {
      const read = this.parseHook(column, String(text))
      if (read === null) return null
      if (read !== undefined) return { value: isEmpty(read.value) ? undefined : read.value }
    }
    return { value: this._parse(column, text) }
  }

  // The row at an index of rows (the rows shown), else of the model's; undefined past the last.
  _rowAt (index, rows) {
    if (!rows) return this._rows[index]
    return index < rows.length ? this._rows[rows.modelIndex(index)] : undefined
  }

  // Applies prepared cell edits, with rows added before the row at at (default: at the end) and columns added
  // at their index.
  _change ({ addedColumns = [], addedRows = [], edits, at }) {
    if (addedColumns.length === 0 && addedRows.length === 0 && edits.isEmpty()) return

    const index = at === undefined ? this._rows.length : clamp(at, 0, this._rows.length)
    this._execute({
      movesRows: addedRows.length > 0,
      rowIds: addedColumns.length > 0 ? null : edits.rowIds(),
      apply: () => {
        for (const { column, index } of addedColumns) this._columns.splice(index, 0, column)
        insertAll(this._rows, index, addedRows)
        edits.apply(this)
      },
      revert: () => {
        edits.revert(this)
        this._rows.splice(index, addedRows.length)
        for (let i = addedColumns.length - 1; i >= 0; i--) this._columns.splice(addedColumns[i].index, 1)
      }
    })
  }

  _reorder (after) {
    const before = this._rows.slice()
    if (after.every((row, index) => row === before[index])) return

    const set = (order) => { for (let i = 0; i < order.length; i++) this._rows[i] = order[i] }
    this._execute({ movesRows: true, rowIds: [], apply: () => set(after), revert: () => set(before) })
  }

  _execute (command) {
    command.apply()
    this._undo.push(command)
    this._redo = []
    this._changed(command)
  }

  // The row index is kept across cell edits: only a command that adds, removes or reorders rows (movesRows)
  // has it built again, which takes a while at many rows.
  _changed (command) {
    if (command.movesRows) {
      this._rowIndexes = null
      this._rowsVersion++
    }
    this._columnIndexes = null
    const change = { rowIds: command.rowIds === undefined ? null : command.rowIds }
    for (const listener of this._listeners) listener(change)
  }

  _invalidate () {
    this._rowIndexes = null
    this._columnIndexes = null
  }

  // Sets a cell's value, keeping the row's values as given when it's a given row changed for the first time.
  _set (row, key, value) {
    if (this._given.has(row.id) && !this._originals.has(row.id)) this._originals.set(row.id, { ...row })
    setValue(row, key, value)
  }

  // A new id is never a given one, even one of a row deleted since.
  _newId (taken = new Set()) {
    let id
    do id = randomId()
    while (taken.has(id) || this._given.has(id) || this.rowIndex(id) >= 0)
    return id
  }

  _extraColumn (key) {
    const column = this._columns[this.columnIndex(key)]
    if (!column) throw new Error(`No column ${key}`)
    if (!column.extra) throw new Error(`Column ${key} is known: it can't be deleted, renamed or retyped`)
    return column
  }

  _checkExtraType (type) {
    if (!this.extraTypes.includes(type)) throw new Error(`An extra column can't be of type ${type}`)
  }

  _defaultExtraType () {
    return this.extraTypes.includes("text") ? "text" : this.extraTypes[0]
  }

  _nextLabel (labels, n) {
    while (labels.includes(this.columnLabel(n))) n++
    return this.columnLabel(n)
  }

  _uniqueKey (base, keys) {
    base = base || "column"
    const taken = new Set([...keys, ...this._deletedKeys, "id"])
    if (!taken.has(base)) return base

    let n = 2
    while (taken.has(`${base}_${n}`)) n++
    return `${base}_${n}`
  }
}

// Rows as arrays, [id, ...values] in the order of columns, as objects. A row of another length throws: its
// values would be in the wrong columns.
function compactRows (rows, columns) {
  const keys = columns.map((column) => column.key)
  return rows.map((values, index) => {
    if (!Array.isArray(values) || values.length !== keys.length + 1) {
      throw new Error(`row ${index + 1} has ${Array.isArray(values) ? values.length : "no"} values, not the ${keys.length} columns' and an id`)
    }
    const row = { id: values[0] }
    for (let i = 0; i < keys.length; i++) if (!isEmpty(values[i + 1])) row[keys[i]] = values[i + 1]
    return row
  })
}

// A number as the locale writes its decimals, without grouping (1234,5 in nl), as values.js reads it back.
function plainNumber (number, locale) {
  const language = String(locale || "en").toLowerCase().startsWith("nl") ? "nl" : "en"
  return new Intl.NumberFormat(language, { useGrouping: false, maximumFractionDigits: 20 }).format(number)
}

function collatorFor (locale) {
  try {
    return new Intl.Collator(String(locale || "en").replace(/_/g, "-"))
  } catch {
    return new Intl.Collator("en")
  }
}

// Inserts items before index, in chunks: a spread of very many arguments overflows the stack.
function insertAll (array, index, items) {
  if (index === array.length) {
    for (const item of items) array.push(item)
    return
  }
  for (let i = 0; i < items.length; i += 10000) array.splice(index + i, 0, ...items.slice(i, i + 10000))
}

function clamp (value, min, max) {
  return Math.min(Math.max(Number(value) || 0, min), max)
}

// Cell edits of one operation: the first value seen before, the last one given after.
class Edits {
  constructor () {
    this._edits = new Map()
  }

  set (row, key, value) {
    if (!this._edits.has(row)) this._edits.set(row, new Map())
    const cells = this._edits.get(row)
    if (cells.has(key)) cells.get(key).after = value
    else cells.set(key, { before: row[key], after: value })
  }

  hasValueIn (row) {
    return [...(this._edits.get(row) || new Map()).values()].some((edit) => !isEmpty(edit.after))
  }

  drop (row, really) {
    if (really) this._edits.delete(row)
  }

  // Leaves out edits that change nothing, once all are known.
  _effective () {
    if (!this._list) {
      this._list = []
      for (const [row, cells] of this._edits) {
        for (const [key, { before, after }] of cells) {
          if (before !== after && !(isEmpty(before) && isEmpty(after))) this._list.push({ row, key, before, after })
        }
      }
    }
    return this._list
  }

  isEmpty () {
    return this._effective().length === 0
  }

  // The ids of the rows whose cells are set.
  rowIds () {
    return [...new Set(this._effective().map(({ row }) => row.id))]
  }

  // Each cell is set through the model, which keeps a given row's values before its first change.
  apply (model) {
    for (const { row, key, after } of this._effective()) model._set(row, key, after)
  }

  revert (model) {
    const list = this._effective()
    for (let i = list.length - 1; i >= 0; i--) model._set(list[i].row, list[i].key, list[i].before)
  }
}
