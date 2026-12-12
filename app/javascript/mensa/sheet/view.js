// Which of a sheet's rows are shown, and in what order: a spreadsheet's filter over its model. No DOM, so it
// can be tested in Node.
//
// Display indexes count the rows shown (the empty row below the last being length); model indexes the
// model's rows. Unfiltered they're the same, and nothing is kept. A filter is a set of conditions, a row being
// shown when it matches all of them: a column's values (as shown) and the rows with errors. They're checked
// when a filter is applied, which hides the rows that don't match: a row edited afterwards stays shown, one
// added is shown, until a filter is applied again (as a spreadsheet does). Filters are a view, never part of
// the model's changes or its undo.
import { formatValue } from "mensa/sheet/values"

export class SheetView {
  // text(column, value), when given, is a value as shown (default: as the column's type writes it); emptyText
  // the text an empty value is listed with.
  constructor (model, { text, emptyText = "(Empty)" } = {}) {
    this.model = model
    this.textHook = text
    this.emptyText = emptyText
    this._columnFilters = new Map()
    this._errorRows = null
    this._hidden = null
  }

  get filtered () {
    return this._hidden !== null
  }

  // The rows shown, without the empty row below the last.
  get length () {
    return this.filtered ? this._shown().length : this.model.rows.length
  }

  // The model index of a row shown; past the last, of the row as far past the model's last.
  modelIndex (displayIndex) {
    if (!this.filtered) return displayIndex
    const shown = this._shown()
    return displayIndex < shown.length ? shown[displayIndex] : this.model.rows.length + displayIndex - shown.length
  }

  // A row's display index, -1 when it's hidden.
  displayIndex (modelIndex) {
    if (!this.filtered) return modelIndex
    const shown = this._shown()
    if (modelIndex >= this.model.rows.length) return shown.length + modelIndex - this.model.rows.length
    let low = 0
    let high = shown.length - 1
    while (low <= high) {
      const middle = (low + high) >> 1
      if (shown[middle] === modelIndex) return middle
      if (shown[middle] < modelIndex) low = middle + 1
      else high = middle - 1
    }
    return -1
  }

  // Where rows added while filtered go: after the last row shown (the end when none is).
  addIndex () {
    const length = this.length
    return length === 0 ? this.model.rows.length : this.modelIndex(length - 1) + 1
  }

  // The values (as distinctValues gives them) a column's rows are shown for, or null when it isn't filtered.
  columnFilter (key) {
    return this._columnFilters.get(key) || null
  }

  get columnFilterKeys () {
    return [...this._columnFilters.keys()]
  }

  get errorsFiltered () {
    return this._errorRows !== null
  }

  setColumnFilter (key, values) {
    if (values) this._columnFilters.set(key, new Set(values))
    else this._columnFilters.delete(key)
    this._apply()
  }

  // The ids of the rows with errors now: only those are shown.
  setErrorsFilter (rowIds) {
    this._errorRows = rowIds ? new Set(rowIds) : null
    this._apply()
  }

  clear () {
    this._columnFilters.clear()
    this._errorRows = null
    this._apply()
  }

  // A column's distinct values as shown, {value, text, count}, over all rows: value is the text matched by
  // its filter ("" for empty), text as it's listed. The most common first (the empty one after others as
  // common); at most limit, of those whose text contains search.
  distinctValues (key, { limit = 500, search = "" } = {}) {
    const column = this.model.columns[this.model.columnIndex(key)]
    if (!column) return []

    const counts = new Map()
    for (const row of this.model.rows) {
      const value = this._text(column, row[key])
      counts.set(value, (counts.get(value) || 0) + 1)
    }
    const needle = String(search).trim().toLocaleLowerCase()
    const collator = collatorFor(this.model.locale)
    const values = []
    for (const [value, count] of counts) {
      const text = value === "" ? this.emptyText : value
      if (needle && !text.toLocaleLowerCase().includes(needle)) continue
      values.push({ value, text, count })
    }
    values.sort((a, b) => b.count - a.count || (a.value === "") - (b.value === "") || collator.compare(a.text, b.text))
    return values.slice(0, limit)
  }

  // Internals

  // A value as shown, "" when empty.
  _text (column, value) {
    if (value === undefined || value === null || value === "") return ""
    if (this.textHook) return String(this.textHook(column, value) ?? "")
    if (typeof value === "object") return JSON.stringify(value)
    return String(formatValue(column.type, value, this.model.locale, column) ?? "")
  }

  // The rows that don't match every condition now are hidden, by id: rows added later aren't among them.
  _apply () {
    this._shownRows = null
    const conditions = []
    for (const [key, values] of this._columnFilters) {
      const column = this.model.columns[this.model.columnIndex(key)]
      if (column) conditions.push((row) => values.has(this._text(column, row[key])))
    }
    if (this._errorRows) conditions.push((row) => this._errorRows.has(row.id))
    if (conditions.length === 0 && this._columnFilters.size === 0) {
      this._hidden = null
      return
    }

    this._hidden = new Set()
    for (const row of this.model.rows) {
      if (!conditions.every((matches) => matches(row))) this._hidden.add(row.id)
    }
  }

  // The model indexes of the rows shown, in order: made again when the model's rows were added, removed or
  // moved since.
  _shown () {
    if (this._shownRows && this._shownVersion === this.model.rowsVersion) return this._shownRows
    const rows = this.model.rows
    const shown = new Int32Array(rows.length)
    let length = 0
    for (let i = 0; i < rows.length; i++) if (!this._hidden.has(rows[i].id)) shown[length++] = i
    this._shownRows = shown.subarray(0, length)
    this._shownVersion = this.model.rowsVersion
    return this._shownRows
  }
}

function collatorFor (locale) {
  try {
    return new Intl.Collator(String(locale || "en").replace(/_/g, "-"))
  } catch {
    return new Intl.Collator("en")
  }
}

export default SheetView
