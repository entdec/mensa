# Sheet Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A `sheet` helper rendering a spreadsheet-like editor inside a form: columns and rows given by the app, edited
in the browser (cells, ranges, paste, rows, extra columns, undo), written as JSON into a hidden input, read back
with `Mensa::Sheet.parse`.

**Architecture:** Ruby side: `Mensa::Sheet` (columns, `parse`), `Mensa::Sheet::Component` (renders a `<mensa-sheet>`
element with its configuration as JSON and the hidden input), the `sheet` helper. Browser side: pure ES modules
without DOM (`values.js` for typed values and TSV, `model.js` for the sheet's state, operations and undo), tested
with Node's test runner; a Stimulus controller (`mensa-sheet`) that draws only the rows in view, handles selection,
keys, clipboard and menus, and writes the hidden input; `mensa/sheet` exporting `registerSheetEditor`.

**Tech Stack:** Rails engine, ViewComponent, Stimulus, importmap, Tailwind (`@apply` in component CSS), Minitest,
Capybara on remote Firefox, `node --test`.

**Spec:** `docs/plans/sheet.md` (read it first; this plan argues from it).

## Global Constraints

- Generic: no app, domain or product names in code, docs, tests or commits (examples: questions, prices, a CSV).
- Helper is `sheet` (as `table`): `sheet(form, attribute, **options)` or `sheet(name:, **options)`.
- Element `<mensa-sheet>`, Stimulus identifier `mensa-sheet`, CSS block `mensa-sheet`.
- Types: `text`, `long_text`, `number`, `date`, `choice`, `boolean`, or a registered editor's name.
- JSON: `{"columns": [{key, label, type, extra?}], "rows": [{"id", <key>: value}]}`; empty trailing rows left out.
- Known columns: movable, never deleted, renamed or retyped; extra columns only with `extra_columns: true`, types
  from `extra_types` (default `[:text]`).
- A value not fitting its type is kept as the string typed and marked; never dropped. Nothing is lost quietly.
- A cell starting with `=` is text (formulas later, spec › Later).
- Labels and messages in `config/locales/{en,nl}.yml` under `mensa.sheet.*`, both languages always.
- 10,000 rows × 30 columns stays responsive: only rows in view (plus 10 either side) are in the DOM.
- JS modules import each other by importmap names (`mensa/sheet/values`), never relative paths.
- Run everything through `bin/de exec`. Work on a branch `feature/sheet`; commit per task; no release in this plan.

## Review Focus

- Pasting from Excel with Windows line endings (`\r\n`), a trailing newline, and quoted cells holding tabs or
  newlines: must land as the same grid, no phantom empty row or column. (Task 2 tests.)
- A Dutch user typing `1.234,5` or `3,5` in a number column, and `31-12-2026` in a date column: stored as 1234.5,
  3.5 and `2026-12-31`, shown as the locale writes them. (Task 2 tests.)
- Rows given without an `id`, or with duplicate ids: each gets a unique id, and the given ones are kept. (Task 3.)
- Submitting while a cell is still being edited: the typed value is in the hidden input (the edit is committed on
  the form's `submit`). (Task 5 system test.)
- Undo after deleting an extra column with data restores the column and every value in it. (Task 3 test.)

---

### Task 1: `Mensa::Sheet` and `parse`

**Files:**
- Create: `app/sheets/mensa/sheet.rb`, `app/sheets/mensa/sheet/column.rb`
- Test: `test/sheets/mensa/sheet_test.rb`

**Interfaces:**
- Produces: `Mensa::Sheet::Column.new(key:, label: nil, type: :text, required: false, readonly: false,
  options: nil, extra: false)` with `#key` (String), `#type` (Symbol), `#to_h` (JSON-ready, `options` as
  `[{value, label}]`, string keys); `Mensa::Sheet.columns(array_of_hashes) -> [Column]`;
  `Mensa::Sheet.parse(json_or_hash, columns:, extra_columns: false, extra_types: [:text]) -> Mensa::Sheet::Data`
  (`#columns` [Column], `#rows` [Hash with string keys, "id" first]); `Mensa::Sheet::Invalid < StandardError`.
  `TYPES = %i[text long_text number date choice boolean]`; any other symbol is an editor type, accepted as given.

- [ ] **Step 1: Write the failing tests** — `parse` returns columns in the given order and rows as hashes; a known
  column missing → `Invalid`; a known column with another type or label key changed → `Invalid`; an extra column
  without `extra_columns` → `Invalid`; an extra column of a type outside `extra_types` → `Invalid`; a row without
  `id` → `Invalid`; a row key that's no column → `Invalid`; malformed JSON → `Invalid`; values are kept as given
  (a string in a number column stays a string).
- [ ] **Step 2: Run** `bin/de exec bin/rails test test/sheets/mensa/sheet_test.rb` — expect failures (uninitialized
  constant).
- [ ] **Step 3: Implement** `Column`, `Sheet.columns`, `Sheet.parse`, `Data` (a `Data.define(:columns, :rows)`).
- [ ] **Step 4: Run** the test — PASS.
- [ ] **Step 5: Commit** `Mensa::Sheet.parse: a sheet's JSON read back, its known columns checked, extra ones only when allowed`.

### Task 2: values and TSV (`mensa/sheet/values`)

**Files:**
- Create: `app/javascript/mensa/sheet/values.js`, `test/javascript/importmap_loader.mjs`,
  `test/javascript/sheet/values.test.mjs`
- Modify: `package.json` (script `"test:js": "node --test --import ./test/javascript/importmap_loader.mjs test/javascript"`),
  `config/importmap.rb` (`pin_all_from root.join("app/javascript/mensa/sheet"), under: "mensa/sheet", to: "mensa/sheet"`)

**Interfaces:**
- Produces: `parseValue(type, text, locale) -> {value, valid}`; `formatValue(type, value, locale, column) -> string`;
  `parseTSV(text) -> string[][]`; `toTSV(grid: string[][]) -> string`. The loader resolves `mensa/<path>` to
  `app/javascript/mensa/<path>.js`, `<path>/index.js` for a folder, and `mensa/components/<path>` to
  `app/components/mensa/<path>.js`.

- [ ] **Step 1: Write the failing tests:**
  `parseValue("number","3,5","nl")` → `{value: 3.5, valid: true}`; `("number","1.234,5","nl")` → 1234.5;
  `("number","1,234.5","en")` → 1234.5; `("number","abc","nl")` → `{value: "abc", valid: false}`;
  `("date","31-12-2026","nl")` and `("date","2026-12-31","nl")` → `"2026-12-31"`; `("date","12/31/2026","en")` →
  `"2026-12-31"`; `("boolean","ja","nl")`, `("boolean","TRUE","en")`, `("boolean","1")` → true;
  `("text","=SUM(A1)")` → the string; `("choice","Betalen", …, column with options)` matches a label or a value;
  empty text → `{value: null, valid: true}`.
  `parseTSV("a\tb\r\nc\td\r\n")` → `[["a","b"],["c","d"]]`; `parseTSV('"x\ty"\t"line1\nline2"')` →
  `[["x\ty","line1\nline2"]]`; `parseTSV('"say ""hi"""')` → `[['say "hi"']]`; `toTSV` quotes cells with tab,
  newline or quote, and round-trips with `parseTSV`.
- [ ] **Step 2: Run** `bin/de exec npm run test:js` — fails (module not found).
- [ ] **Step 3: Implement** `values.js` and the loader (`resolve` hook per Node's module customization API).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet's values: numbers and dates as the locale writes them, yes/no, choices, and tab-separated text as Excel copies it`.

### Task 3: the model (`mensa/sheet/model`)

**Files:**
- Create: `app/javascript/mensa/sheet/model.js`, `test/javascript/sheet/model.test.mjs`

**Interfaces:**
- Consumes: `parseValue`, `parseTSV` (Task 2).
- Produces: `class SheetModel` — `new SheetModel({columns, rows, extraColumns, extraTypes, locale})`;
  `columns`, `rows` (arrays; each row `{id, ...values}`); `invalid(rowId, key) -> boolean`;
  `setCells(changes: [{rowId, key, text}])`; `clear(range)`; `paste(at: {row, col}, grid: string[][]) -> {skipped}`;
  `insertRows(index, count)`; `deleteRows(rowIds)`; `moveRows(rowIds, toIndex)`; `sortBy(key, direction)`;
  `addColumn(index, {label, type}) -> key`; `renameColumn(key, label)`; `retypeColumn(key, type)`;
  `moveColumn(key, toIndex)`; `deleteColumn(key)`; `undo()`, `redo()`, `canUndo`, `canRedo`;
  `toJSON() -> {columns, rows}`; `onChange(callback)`. A range is `{top, left, bottom, right}` in row and column
  indexes. Ids: `"r_" + 8 random base36 chars`; extra keys: label lowercased, non-alphanumerics to `_`, trimmed,
  made unique with `_2`, `_3`; key kept on rename.

- [ ] **Step 1: Write the failing tests** — given rows keep their ids; rows without id or with a duplicate get new
  ones; `setCells` on a number column with `"abc"` keeps `"abc"` and `invalid` is true; an empty `required` cell in a
  filled row is `invalid`, in an empty row not; `setCells` on a `readonly` column changes nothing; editing the row below the
  last adds a row (`setCells` with `rowId: null` appends); `paste` past the last row adds rows, past the last
  column adds extra columns when `extraColumns`, else returns `skipped > 0` and changes only what fits; one value
  pasted over a range of 3×2 fills it; `deleteRows` then `undo` restores rows and order; `deleteColumn` of an
  extra column with values then `undo` restores column, position and every value; `deleteColumn`,
  `renameColumn`, `retypeColumn` on a known column throw; `sortBy` reorders rows (empty last) and undoes;
  `moveRows` moves a block; `toJSON` leaves out empty trailing rows, marks extra columns `extra: true`, columns in
  current order; `redo` after `undo` reapplies; a new change after `undo` clears the redo stack.
- [ ] **Step 2: Run** `bin/de exec npm run test:js` — fails.
- [ ] **Step 3: Implement** `SheetModel`; every operation is a command with `apply` and `revert` pushed on the undo
  stack (one stack entry per user action; a paste is one entry).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet's model: cells, rows and columns changed as one undoable step each, extra columns only when allowed`.

### Task 4: the component and the `sheet` helper

**Files:**
- Create: `app/components/mensa/sheet/component.rb`, `component.html.erb`, `component.css`
- Modify: `app/helpers/mensa/application_helper.rb`, `app/assets/stylesheets/mensa/application.css` (import the
  CSS), `config/locales/en.yml`, `config/locales/nl.yml` (`mensa.sheet.*`: menu items, "Column %{n}", the confirm
  for deleting a column with data, "%{count} cells didn't fit", the invalid marks' titles)
- Test: `test/components/mensa/sheet/component_test.rb`

**Interfaces:**
- Consumes: `Mensa::Sheet.columns` (Task 1).
- Produces: `sheet(form = nil, attribute = nil, name: nil, columns:, rows: [], extra_columns: false,
  extra_types: [:text], sortable: true, errors: {}, height: nil)`; markup
  `<mensa-sheet class="mensa-sheet" data-controller="mensa-sheet">` holding
  `<script type="application/json" data-mensa-sheet-target="config">` with `{columns, rows, extraColumns,
  extraTypes, sortable, errors, locale, storageKey, i18n}` and `<input type="hidden" name=… data-mensa-sheet-target="input">`
  whose value is the initial `{columns, rows}` JSON (so an untouched sheet submits what it got). With a form
  builder the name is `form.object_name[attribute]`. `storageKey` is `"mensa:sheet:" + name`.

- [ ] **Step 1: Write the failing tests** — with a form builder, the input's name is `list[sheet]`; with `name:`, that
  name; the config JSON holds the columns (`to_h`), rows, options and Dutch labels under `I18n.with_locale(:nl)`;
  the input's initial value parses back with `Mensa::Sheet.parse` to the same rows; `extra_columns` false is in
  the config.
- [ ] **Step 2: Run** `bin/de exec bin/rails test test/components/mensa/sheet/component_test.rb` — fails.
- [ ] **Step 3: Implement** the component, helper and locales. CSS: the table's look (borders, header, the selected
  cell's ring as the table's editable cells), a scrolling box (`height`, default `32rem`) with sticky header and
  row-number column, light and dark.
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet helper: a sheet's columns and rows rendered for the browser with the form's hidden input`.

### Task 5: drawing, selecting and editing

**Files:**
- Create: `app/components/mensa/sheet/component_controller.js`, `app/components/mensa/sheet/renderer.js`
- Modify: `app/javascript/mensa/application.js` (register `mensa-sheet`)
- Create (dummy): `test/dummy/app/controllers/sheets_controller.rb` (`show` renders a form with a sheet of three
  known columns — text required, number, date — and 3 rows; `create` parses with `Mensa::Sheet.parse`, renders
  `show` again with the parsed JSON in `<pre id="result">`), `test/dummy/app/views/sheets/show.html.erb`, route
  `resource :sheet, only: %i[show create]` (params `?extra=1`, `?rows=10000` vary it)
- Test: `test/system/mensa/sheet_test.rb`

**Interfaces:**
- Consumes: `SheetModel`, `formatValue` (Tasks 2–3); the config and input targets (Task 4).
- Produces: `renderer.js` `class SheetRenderer` — `new SheetRenderer(element, model, options)`, `render()`,
  `cellAt(row, col) -> HTMLElement|null`, `scrollIntoView(row, col)`; the controller's `selection`
  (`{anchor: {row, col}, focus: {row, col}}`) and `range()` for Tasks 6–8; cells carry `data-row` and `data-col`
  indexes; grid ARIA (`role="grid"`, `aria-rowcount`, `aria-colcount`, `aria-rowindex`, `aria-colindex`,
  `aria-selected`).

- [ ] **Step 1: Write the failing system tests** — the sheet shows the given rows; clicking a cell and typing
  replaces its value, Enter saves and moves down, Tab saves and moves right, Escape cancels; F2 edits keeping the
  value; a `readonly` cell doesn't open an editor; typing in the empty row below the last adds a row; submitting sends the edited JSON (`#result` shows the
  new value); submitting while a cell is being edited includes the typed value; a word in the number column is
  marked invalid (`.mensa-sheet__cell--invalid`) and still submitted; `?rows=10000` renders fewer than 200 `tr`
  and scrolling to the end shows the last row.
- [ ] **Step 2: Run** `bin/de exec bin/rails test test/system/mensa/sheet_test.rb` — fails.
- [ ] **Step 3: Implement** the renderer (a spacer above and below the drawn rows; row height fixed by CSS, read
  once) and the controller (model from the config; keys as the table's: arrows, Home, End, Enter, F2, typing,
  Escape, Tab; the input written on the model's change, debounced 150 ms, and synchronously on the form's
  `submit`).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet in the browser: only the rows in view drawn, a selected cell edited as in tables, the form's input kept up to date`.

### Task 6: ranges, clipboard and undo

**Files:**
- Modify: `app/components/mensa/sheet/component_controller.js`, `component.css`
- Test: `test/system/mensa/sheet_test.rb`

**Interfaces:**
- Consumes: `SheetModel#paste`, `#clear`, `#undo`, `#redo`; `parseTSV`, `toTSV`.

- [ ] **Step 1: Write the failing system tests** — Shift+arrows and dragging select a range (cells get
  `.mensa-sheet__cell--in-range`); clicking a column header selects the column, a row number the row; a `paste`
  event (dispatched with a `DataTransfer` holding `"a\tb\r\nc\td\r\n"`) at the last row adds a row and fills 2×2;
  pasting wider than the sheet without extra columns shows the "didn't fit" message; with `?extra=1` it adds a
  column; a `copy` event puts the range's TSV on the clipboard data; Delete clears the range; Cmd/Ctrl+Z undoes
  the paste and Shift+Cmd/Ctrl+Z redoes it.
- [ ] **Step 2: Run** — fails.
- [ ] **Step 3: Implement** range selection, `copy`/`cut`/`paste` listeners (text/plain TSV, and text/html table on
  copy), Delete/Backspace, undo keys (not while a cell's editor is open: then the input's own undo).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet's ranges: selected by keys or dragging, copied and pasted as Excel does, cleared, and undone`.

### Task 7: row and column menus

**Files:**
- Modify: `app/components/mensa/sheet/component_controller.js`, `renderer.js`, `component.css`, locales
- Test: `test/system/mensa/sheet_test.rb`

**Interfaces:**
- Consumes: `SheetModel` row and column operations (Task 3).

- [ ] **Step 1: Write the failing system tests** — the row number's menu inserts above and below and deletes;
  dragging a row's handle moves it (and with `sortable: false` there's no handle and no sort items); the column
  menu's A–Z sorts and undo restores; a known column's menu has no Rename, Type or Delete; with `?extra=1`: Add
  column right adds "Kolom 4" (Dutch), Rename changes its label, Type lists `extra_types`, Delete on a column with
  data asks first (dismissing keeps it), and the submitted JSON has the column with `extra: true`; a dragged
  column width is still there after reloading.
- [ ] **Step 2: Run** — fails.
- [ ] **Step 3: Implement** the menus (a popover per header, keyboard reachable: the context-menu key or
  Shift+F10 opens it on the selected cell's row or column), row dragging, column moving by its menu (Move left,
  Move right), widths in `localStorage` under `storageKey` (in try/catch).
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet's rows and columns: inserted, moved, sorted and deleted from their menus; extra columns added, renamed and retyped`.

### Task 8: cell types and the app's editors

**Files:**
- Create: `app/javascript/mensa/sheet/index.js` (`registerSheetEditor(name, {render, edit, paste})`,
  `sheetEditor(name)`)
- Modify: `component_controller.js`, `renderer.js`, `component.css`; dummy `test/dummy/app/javascript/application.js`
  (registers an editor `"stars"`: render `"★".repeat(value)`, edit resolves with `prompt`-less fixed 3, paste
  parses a digit) and the dummy sheet gets `long_text`, `choice`, `boolean` and `stars` columns with `?types=1`
- Test: `test/system/mensa/sheet_test.rb`

**Interfaces:**
- Consumes: `formatValue`, `parseValue`; produces `mensa/sheet`'s `registerSheetEditor` and `sheetEditor`.

- [ ] **Step 1: Write the failing system tests** — a long text cell shows its first line and edits in a larger
  field over the cell (Enter a new line, Cmd/Ctrl+Enter saves); a choice cell edits with a select of its options'
  labels and submits the value; Space toggles a boolean cell; a date cell shows `31-12-2026` in Dutch and submits
  `2026-12-31`; the `stars` cell renders by the app's editor, Enter opens its edit and stores 3, pasting `"2"`
  stores 2; an unregistered editor type shows its value as text and doesn't edit.
- [ ] **Step 2: Run** — fails.
- [ ] **Step 3: Implement.**
- [ ] **Step 4: Run** — PASS.
- [ ] **Step 5: Commit** `The sheet's cell types: long text, choices, yes/no and dates, and editors an app registers`.

### Task 9: errors, documentation and the changelog

**Files:**
- Modify: `component_controller.js`, `renderer.js`, `component.css`; dummy `SheetsController#create` (an error
  for every row whose text column is "fout", and `"_row"` for a row whose number is negative, rendered with
  `errors:`); `README.md` (a "Sheets" section: the helper, options, the JSON, `Mensa::Sheet.parse`,
  `registerSheetEditor`, the keys; formulas not yet); `CHANGELOG.md` (Unreleased)
- Test: `test/system/mensa/sheet_test.rb`

- [ ] **Step 1: Write the failing system tests** — after submitting a row with "fout", that cell is marked
  `.mensa-sheet__cell--error` with the message as its title and the row's other values are as submitted; a
  `"_row"` error marks the row number; errors don't block submitting again.
- [ ] **Step 2: Run** — fails.
- [ ] **Step 3: Implement**, and write the README section and the changelog entry.
- [ ] **Step 4: Run** the whole suite: `bin/de exec bin/rails test`, `bin/de exec bin/rails test:system`,
  `bin/de exec npm run test:js`, `bin/de exec bundle exec standardrb` on the changed Ruby — all pass.
- [ ] **Step 5: Commit** `The sheet shows the app's errors per cell and per row; README and changelog`.
