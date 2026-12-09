# Sheet: a table edited like a spreadsheet

**Draft, 9 December 2026.** A second mode next to Mensa's tables: data given as a whole, edited freely in the
browser, cells, rows and columns, and handed back as a whole.

## Why

Mensa's tables show records from a scope and can edit a cell in place (`editable`, `update`), one `PATCH` per cell
to one record. That is right for records, and wrong for data that isn't records yet, or never will be:

- a list an app keeps as JSON on one record, whose columns its users decide (a list of questions and answers, of
  prices, of names and logos);
- an uploaded file before it's imported: its rows are lines in a CSV, its columns the file's headers, and someone
  needs to fix a value, delete a row or add a column before it's read;
- a list of people with data of the user's own next to the known fields (a mailing list's subscribers with
  metadata).

What these want is a spreadsheet: type anywhere, paste a block from Excel, add a row by typing below the last,
add a column when the data needs one. Apps now reach for Tabulator or a grid of their own, which looks and behaves
unlike the tables around it.

## Goals

- **A sheet**: columns and rows given by the app, edited in the browser, and sent back with the form it's in.
- **Spreadsheet editing**: a selected cell and a selected range, typing, pasting and copying blocks (tab-separated,
  as Excel and Numbers copy), adding and deleting rows, moving them, undo and redo.
- **Flexible columns**: the app's known columns, and, when it allows, columns the user adds, renames, retypes,
  moves and deletes. Known columns stay (they can't be deleted, renamed or retyped); added ones are the user's.
- **Typed cells**: text, long text, number, date, choice, yes/no, and editors of the app's own (an upload, a rich
  text field) registered in JavaScript.
- **Large enough for a file**: ten thousand rows of thirty columns stay quick (rows rendered as they scroll into
  view).
- **Mensa's look and keys**: the table's styles, its selected cell and its keyboard (arrows, Home, End, Enter, F2,
  typing, Escape, Tab), so a sheet feels like the tables beside it.

## Non-goals

- Formulas, for now (see Later). Cell formatting, merged cells, frozen panes beyond the header and the row numbers,
  several sheets.
- Paging, filters, views, exports and batch actions of the table: a sheet holds all its rows in the browser.
- Saving per cell, or several people editing at once. That's the table's `editable` mode, for records.
- Mapping a file's headers to known columns (what an importer does before or after the sheet).

## Anti-goals

- **Losing data quietly.** A paste wider than the sheet, a value that doesn't fit its column's type, a column
  deleted with data in it: the sheet says so (marks the cell, asks), never drops it unseen.
- **Mensa knowing the app.** The sheet is generic: what a column means, where the data is kept and who may edit it
  are the app's.

## Approaches

1. **A form field (chosen).** The sheet renders inside the app's form, writing its data as JSON into a hidden input;
   the form's own submit (a save bar, a button) sends it, and the app's controller saves it as it saves any field,
   with its own authorization and validation. No endpoint, no class to look up, nothing about records; the page
   decides when to save. Cost: the data goes in one request (fine up to a few megabytes, which ten thousand rows
   are), and errors come back by rendering the form again.
2. **A sheet class with its own endpoints**, as tables have (`/tables/:id/rows`): load and save through Mensa, with a
   load and a save block. More machinery (authorization hooks, a lookup by name, the data's owner in params) for
   what a form field does, and a second save next to the page's. Rejected for now; it could come for data too large
   for one request.
3. **Wrapping Tabulator** (or another grid). Quick, but another look, another keyboard and a large script for a few
   features, and paste, undo and flexible columns still need work around it. Rejected.

## The design

### In the view

```erb
<%= form_with model: @list do |f| %>
  <%= sheet f, :sheet,
        columns: [
          {key: "question", label: "Question", type: :text, required: true},
          {key: "answer", label: "Answer", type: :long_text},
          {key: "category", label: "Category", type: :choice, options: ["General", "Payments"]}
        ],
        rows: @list.rows,                 # [{"id" => "…", "question" => "…", …}, …]
        extra_columns: true,              # the user may add columns
        extra_types: [:text, :number, :date], # and choose these types for them
        sortable: true,                   # rows may be dragged and sorted
        errors: @list.sheet_errors %>     # {"row id" => {"column key" => "message"}}
<% end %>
```

`sheet(form, attribute, …)`, or `sheet(name: "list[sheet]", …)` without a form builder, renders a
`<mensa-sheet>` element and the hidden input. Without `extra_columns`, the columns are the given ones only.

### What comes back

The hidden input holds, on every change, the whole sheet:

```json
{
  "columns": [
    {"key": "question", "label": "Question", "type": "text"},
    {"key": "answer", "label": "Answer", "type": "long_text"},
    {"key": "note", "label": "Note", "type": "text", "extra": true}
  ],
  "rows": [
    {"id": "r_8f2k1", "question": "…", "answer": "…", "note": "…"}
  ]
}
```

- **Columns** in the user's order; extra ones marked, their keys made from their labels (unique, lowercase, `_`),
  kept when the label changes later.
- **Rows** in the user's order, each with an `id`: the app's when it gave one, a new random one for a new row, so an
  app can tell rows apart across saves. Empty trailing rows are left out.
- Values as typed: strings, numbers as numbers, dates as ISO dates, yes/no as booleans, a choice as its value,
  an app editor's value as it returns it. A value that doesn't fit its type (a word in a number column) is kept as
  the string typed and marked in the sheet; the app's validation decides.

`Mensa::Sheet.parse(json, columns:, extra_columns:)` reads it on the server: it checks the shape, that the known
columns are all there with their key and type, that extra columns only appear when allowed and of an allowed type,
and returns `columns` and `rows` (hashes), or raises `Mensa::Sheet::Invalid`. The app keeps them as it likes.

### Columns

- **Known** columns (given by the app): may be moved, not deleted, renamed or retyped. `required: true` marks an
  empty cell in a filled row. `readonly: true` shows but doesn't edit (an id, a computed value).
- **Extra** columns (`extra_columns: true`): renamed in their header (double-click it, or F2 on the selected column,
  Ctrl+Space selecting it); the header's menu has Add column left and right, Type
  (of `extra_types`), Move and Delete. Deleting one with data asks first. A new column's label is "Column N" until
  renamed. Changing a type keeps the values; those that don't fit are marked.
- Without known columns (`columns: []`, `extra_columns: true`) every column is the user's: the sheet starts with
  one, "Column 1", to rename and add to. A sheet keeps at least one column: the last has no Delete.
- Widths are dragged at the header's edge and kept per sheet in the browser, as the table keeps its column order.

### Rows

- A row number column at the left, sticky, with the row's menu: Insert above, Insert below, Delete, and a handle to
  drag (`sortable`). A selected range of rows is deleted or moved at once.
- Typing in the empty row below the last adds a row; so does pasting past the end.
- Sorting by a column (the column's menu, A–Z and Z–A) reorders the rows themselves, as a spreadsheet does, and can
  be undone. With `sortable: false` there's neither dragging nor sorting.

### Selecting, editing, pasting

- A selected cell, moved as in tables; Shift with arrows, or dragging, selects a range; clicking a column's or a
  row's header selects all of it.
- Typing, Enter or F2 edits the cell; Enter saves and goes down, Tab right, Escape cancels. Delete or Backspace
  clears the range.
- **Copy and cut** write the range as tab-separated text (and HTML, for Word). **Paste** reads tab-separated text
  (from Excel, Numbers, Google Sheets, or the sheet itself) into the range from the selected cell, adding rows as
  needed, and columns as needed when `extra_columns` (else it says what didn't fit). One value pasted over a
  range fills it.
- **Undo and redo** (Ctrl/Cmd+Z, Shift+Ctrl/Cmd+Z) for every change, cells, rows and columns, kept while the page
  is open.

### Cell types

| Type | Shown | Edited |
|---|---|---|
| `text` | the text, one line | an input |
| `long_text` | its first line | a larger field over the cell (Enter a new line, Cmd+Enter saves) |
| `number` | right aligned | an input, a decimal comma or point |
| `date` | as the locale writes it | a date input; pasted `31-12-2026` and `2026-12-31` both read |
| `choice` | the option's label | a select of `options` |
| `boolean` | a check | Space toggles |
| an editor of the app's | its `render` | its `edit` |

An app's editor, for a type such as an image or rich text:

```js
import { registerSheetEditor } from "mensa/sheet"

registerSheetEditor("image", {
  render(value) { /* an element or a string for the cell */ },
  edit(value, cell) { /* opens what it needs, resolves with the new value, or null to cancel */ return promise },
  paste(text) { /* a pasted string to a value, or undefined to refuse */ }
})
```

A column of type `"image"` then uses it. Unregistered, it shows the value as text and doesn't edit.

### Errors

The app gives `errors:` back when it renders the form again: a cell's message shows on hover and the cell is
marked; an error for a whole row (key `"_row"`) marks the row number. The sheet's own marks (a type that doesn't
fit, a required cell empty) look the same and don't block submitting.

### Size and speed

The sheet renders only the rows in view (and a few around them), in a scrolling box with a sticky header, so ten
thousand rows are as quick as fifty. The hidden input is written after a change settles, not on each key.

### Accessibility

`role="grid"` with `aria-rowcount`, `aria-colcount` and each cell's `aria-rowindex` and `aria-colindex` (as rows are
rendered only in view), the selected cell `aria-selected`, its editor labelled by its column. Every action of the
menus has a key.

### Language

Labels and messages in Mensa's locales (`mensa.sheet.*`, English and Dutch).

## Later: formulas

Not now, but the design keeps the way open:

- A cell typed starting with `=` is text for now (the sheet doesn't read it; a paste from Excel brings values, not
  formulas, as Excel copies them).
- In the JSON, a value stays a plain value; a formula cell can later be an object (`{"formula": "=SUM(B2:B9)",
  "value": 42}`), so an app reading `value` keeps working, and `Mensa::Sheet.parse` can be told whether it accepts
  them.
- Rows have ids and columns keys, so a formula can later refer by them (as a table refers to its columns), not only
  by A1 positions that shift when rows move; undo already records every change, which recalculating would hook
  into.

## Left to the builder

- Whether the selected cell's keyboard is shared code with the table's (`component_controller.js`) or the sheet's
  own; the keys and their behaviour are the same.
- The row `id`'s form, and the extra column key's rules beyond unique and lowercase.
- How the column and row menus look, within the table's styles.
- Tests: `Mensa::Sheet.parse` (shapes, known columns, extra columns allowed or not, types); system tests in the
  dummy app for editing, Tab and Enter, pasting a block (extending rows and columns), adding and deleting rows and
  columns, undo, sorting, an app editor, errors shown, and the hidden input's JSON submitted; ten thousand rows
  scrolling.
