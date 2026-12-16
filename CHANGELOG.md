# Changelog

## Unreleased

## 0.15.1 (2026-12-16)

- A sheet loading JSON lines whose stream ends with fewer rows than its
  `total` said says the rows couldn't be loaded, as when the load breaks off,
  rather than taking the rows that came for the whole sheet (a proxy or the
  app can end a stream cleanly after an error). More rows than `total` is
  fine.

## 0.15.0 (2026-12-15)

- A page past the last one (remembered from another record, say) shows the
  last page instead of an empty table; an uncounted table past its rows goes
  back to the first page.
- A table declares the params that are the context it's shown in with
  `param :customer_id` (a block narrows the relation, `label:` gives the value
  for people, `title:` its name) instead of reading them in `scope`;
  `params_required true` leaves it without rows when none is present. They narrow everything built
  on the table's scope, also the endpoints of row actions, commands, rows and
  batch actions, so these can't reach records outside the context they're
  given. A param narrows, it doesn't authorize: params come from the browser,
  so access control stays in `scope` (e.g. `policy_scope`), and
  `params_required` only keeps a table without its param from showing all
  rows. Undeclared params work as before. The README's "Table params" says how
  to convert.
- A declared param present shows as a locked pill behind the eye button, with
  the view's filters: no remove button, never sent as a filter, kept when the
  filters are cleared. The icon is `param_pill_locked` in `config.icons`.
- A page starts a table with filters people may remove with `filters:`
  (`table :orders, filters: {anonymized: {value: true}}`): they're the
  default view's filters, behind the eye button, and reset returns to them.
- The state the browser remembers for a table (page, filters, search, sort,
  view, grouping, aggregates, folded rows and collapsed groups, whether the
  view's filters show behind the eye, the placeholder's row count) is kept per
  table, params and starting filters, so one record's state isn't replayed on
  another's; column order and hidden columns stay per table, so a reset on one
  record clears them on all. Exports are kept per params and starting filters
  too. State saved before the upgrade for a table with params or starting
  filters isn't carried over, once, and stays in localStorage, as does that of
  records not visited again.

## 0.14.1 (2026-12-12)

- Until a table's rows arrive it shows a placeholder: its columns' names over
  rows of bars, as many as the browser last saw for that table (ten the
  first time), so the page doesn't jump when they come. Not a `<table>`, so
  what waits for `tbody tr` doesn't find it. `config.placeholder = false`
  leaves the table empty until then.
- A table's rows render a third faster (a page of 20 users 18.7 ms to 13.3 ms,
  of customers 16.5 ms to 10.7 ms), with the same HTML:
  - a row renders its cells itself, rather than a component per cell
    (`Mensa::Cell::Component` is gone);
  - a cell's text only goes through the sanitizer when it has something for
    it (`<`, `>`, `&`, a non-breaking space, a carriage return, a NUL or
    bytes that aren't valid), as other text comes out as it went in;
  - a row's link is worked out once per row, and the table's state it
    carries once per table;
  - a table's `model` and `scope` blocks run once per table;
  - a row action's link is written once per table, each row's href filled
    in, and the path of one with `process` comes from the routes once
    (42 µs to 6 µs a link).

## 0.14.0 (2026-12-12)

- `definition do ... end` is deprecated: a table's definition is written in
  its class body, as the README and the generator do. The block still works,
  with a deprecation warning (`Mensa.deprecator`, registered with the app's
  deprecators). The dummy app and the tests no longer use it.
- `count false` in a table's definition pages it without counting its rows:
  no total, a next page while there are more. Mensa logs a table whose count
  takes `Mensa.config.slow_count` seconds (0.5 by default) or more, once, as
  one to give it.
- The dummy app's accounts know whether they have sub-accounts with their
  rows, rather than asking for each row, and the README says how.

- `previous_record` and `next_record` ask the database for a record's
  neighbours in one query (`LAG` and `LEAD` over the table's order), instead
  of loading every row of the table: at 100,000 rows 60 ms instead of 450 ms,
  without the rows in memory. Ties in the order fall by the primary key.
- A table builds its rows, views and an editable column's choices once per
  render, not each time they're asked for.

- MySQL 8, MariaDB 10.2 and SQLite 3.25 or newer, next to PostgreSQL: the
  SQL that differs between them is in an adapter per database
  (`Mensa::Adapters::Postgresql`, `Mysql`, `Mariadb`, `Sqlite`), picked by
  the connection of a table's model. Fuzzy search stays PostgreSQL's, elsewhere
  search is basic. A tree's query no longer needs arrays or `LATERAL`.
- The gem no longer depends on `pg`: add your database's gem to your app.
- Mensa's migrations make text ids and `json` columns outside PostgreSQL, and
  give the `user` references the type of the `users` table's id, which was
  always `uuid`. Existing databases are left as they are.
- `Mensa::Export#config` and `Mensa::TableView#config` are JSON attributes,
  also where the database stores JSON as text (MariaDB).
- `sheet(..., submit: :changes)` submits only what changed (changed rows,
  added rows with the id of the row before them, removed ids, a new order),
  read back with `Mensa::Sheet.parse_changes`, so a large sheet's save sends
  what was edited. Rows need ids then.
- `sheet(..., rows_url: "/rows.json")` loads the sheet's rows from a URL, as
  arrays (`{"rows": [[id, values…]], "errors": {…}}`), so a large sheet's rows
  aren't in the page. While loading the sheet is `aria-busy`, when done it
  dispatches `mensa:sheet-loaded`. A sheet whose rows didn't load, or came
  with a row that hasn't one value per column, says so and submits nothing,
  which `Mensa::Sheet.parse` refuses. `rows_url:` with `rows:` or `errors:`
  raises `ArgumentError`: the errors come with the rows.
- `rows_url:` may answer with JSON lines (`application/x-ndjson`: an optional
  `{"total": n}`, then `{"rows": […], "errors": {…}}` lines), read as they
  arrive: the sheet is drawn and editable from the first line, later lines are
  appended (not undone, their changes tracked as given rows'), and a counter
  under the grid says "Loading rows… 120,000 of 400,000" until the last.
  `element.loading`, a bubbling `mensa:sheet-rows` (`detail: {loaded, total}`)
  after each line and `mensa:sheet-loaded` after the last. Filters, sorting,
  the empty row below the last and pasting past the rows loaded wait for the
  last row, as does the whole sheet's input (`submit: :changes` saves the
  changes made so far). A load that breaks off partway keeps the rows that
  came, with filters and sorting still off; `order` then lists only the rows
  received. An extra column's type can't be changed while rows load; with
  `filter_errors: true` a cell being typed in when the last line arrives
  stays open, the filter applying when it closes. `detail.loaded` and the
  counter count the rows received, not the rows after the user's inserts
  and deletes. Lines with neither rows nor a numeric total are skipped. A
  response that isn't JSON lines is read as before.
- A sheet stays quick at 400,000 rows: editing (also with an error on every
  row), deleting many rows or a column and their undo, and what's submitted.
- `element.flush()` saves a cell being edited and writes the sheet's input
  now, as the form's submit does, for a page that reads the input or sends
  the form itself.
- A sheet's first columns can be frozen (`frozen: true` in `columns:`): they
  stay in view while the sheet scrolls sideways, and the column menu doesn't
  move or insert a column into or out of them. Frozen columns come first, or
  `Mensa::Sheet.columns` raises `ArgumentError`.
- A sheet's columns take a hint (`hint:`, the header's title) and a class
  (`class_name:`, on the header and every cell), settable from the page with
  `element.setColumn(key, {hint, className})`, and the sheet tells the page
  when its columns change (a bubbling `mensa:sheet-columns`, once drawn and
  after every added, renamed, retyped, moved or deleted column, undo and redo
  included); `element.columns()` returns them at any time. Hint and class
  aren't submitted. A column's `to_h` gives it back through
  `Mensa::Sheet.columns`.
- A sheet filters its rows: by a column's values ("Filter…" in its menu, the
  values as shown with a search field over them) and to the rows with errors
  (above the sheet while a row has one; `filter_errors: true`, or
  `element.filterErrors(on)` from the page). A filtered column's header has a
  mark; "Clear filters" shows every row. While filtered, editing, copying,
  pasting and deleting act on the rows shown, added rows go after the last
  shown, and undo works across filtering. A filter changed from the page
  while a cell is being edited saves the edit into its own row first, and a
  deleted column's filter goes with it. Filters aren't submitted.

## 0.13.0 (2026-12-11)

- `sheet(form, :attribute, columns: …, rows: …)`: a spreadsheet-like form
  field. Cells are edited by their type (text, long text, number, date,
  choice, yes/no, or an editor of your own with `registerSheetEditor`),
  with the keyboard, copy, cut and paste from Excel, undo and redo, ranges,
  row and column menus, dragging and sorting rows, and extra columns when
  allowed (`extra_columns:`; with no known columns the sheet starts with
  one of the user's).
- An editor of your own registered with `typing: true` starts on a character
  typed in a selected cell: its `edit(value, cell, typed)` gets the character.
- The form submits the whole sheet as JSON, read back on the server with
  `Mensa::Sheet.parse`; a value that doesn't fit its type is kept as typed
  and marked. The app's `errors:` mark cells and rows; a row with an error
  (a cell's or a `_row` one) is tinted red across, frozen columns too, until
  its errors clear. Formulas aren't supported yet.
- Menus' items (columns, group by, views, save, a sheet's menu) are rounded and
  inset from the menu's edge, as the filter menu's; the views button's hover is
  rounded too.
- The views menu and its submenu have the filter menu's spacing: inset by
  0.5rem, items 0.5rem high padding.
- The views button is as high as the toolbar's other buttons, padded and
  highlighted on hover as they are.

## 0.11.4 (2026-12-07)

- A saved view without an owner (`user_id` nil), shown to everyone, has no
  menu: nobody can rename or delete it, as the views controller only finds the
  user's own, so it's shown as the table's own views are.

## 0.11.3 (2026-12-06)

- `format :relative` for date and time columns: "about 3 hours ago", "in 2
  days", "Yesterday" within its `within` (a week by default), the date further
  off, the time itself in a `<time>`'s title; a CSV export has the time
  itself.
- `config.column_formats` gives columns without a format of their own one by
  their name (`{created_at: :relative, updated_at: :relative}`).
- Every icon is configurable (`config.icons`): a boolean cell's check and
  cross (`cell_true`, `cell_false`) and a filter's chosen value and operator
  (`filter_value_selected`, `filter_operator_selected`) were fixed to Font
  Awesome's solid ones, so an app with the light (Pro) icons had a few solid
  ones left.

## 0.11.2 (2026-12-04)

- A column hidden by default (`visible false`) shows once it's turned on in
  the column customizer: the customizer's state, the order with what's
  hidden, decides every column's visibility, where it could only hide.
  The verifier sends the columns hidden by default as hidden with an order,
  as the customizer does.

## 0.11.1 (2026-12-04)

- The column customizer shows one eye icon per column again, not both: its
  rules hiding the other one are important, as an icon font's own CSS
  outside the cascade layers (a Font Awesome kit) won over them.

## 0.11.0 (2026-12-03)

- Trees: `tree parent: :parent_id, position: :position` shows a table's rows
  as a tree, for hierarchies such as accounts and their sub-accounts,
  categories or an org chart. Rows come depth first, siblings by their
  position; the first column is indented with a toggle that folds a row's
  children, remembered per table. A search or filter shows the rows that
  match and their ancestors, these dimmed. A page is whole top-level
  subtrees, up to `tree_page_size` rows (200). A tree isn't sorted by its
  columns or grouped.
- Editing in cells: `editable` on a column and the table's `update` edit a
  cell in place, as text, a number, a date, a time or a select, saved by
  `PATCH /tables/:table_id/rows/:id`, after which the rows are rendered
  again. What doesn't save is shown at the cell.
- Keyboard commands: `command :name do key "Tab"; process { … } end` does
  something to the selected row (indenting it, moving it, adding one below),
  by `POST /tables/:table_id/commands/:name/:record_id`, and selects the row
  it gives, editing it with `edit true`.
- A table with editable cells or commands has a selected cell, moved with
  the arrows, Home and End; Enter, F2 or typing edits it, Tab and Shift+Tab
  go on to the next or previous editable cell.
- `table :name, pane: true` leaves room beside the rows, and the
  `mensa:rows` event tells where each row is, to draw against them (a
  timeline, bars).
- Rows have `data-mensa-id`.

## 0.10.1

- The export dialog names a table by its model's name in the plural
  ("Export automations"), not by the table's own name humanized ("Export agito
  automations"). Dutch: "Exporteer automatiseringen".
- `Mensa.config.tour = false` switches off the table tour.

## 0.10.0

- Batch actions can work on every row matching the current search and filters:
  once the whole page is checked, the batch bar offers "Select all (N)", and
  then "Only this page" to go back. Mensa finds those rows again from
  the table's state, like exports do. An action without a form asks to
  confirm before it runs on all of them.
- The records a batch action gets are always limited to the table's scope.
  Before, they were looked up by the submitted ids in the whole model, so a
  tampered request could reach records the table doesn't show.
- A batch action can have a `form` partial, which Mensa shows in a dialog
  before running the action, rendered with the app's form builder. Its
  `process` can take a second argument, `batch`, with the submitted fields
  (`batch.params`), `errors` that keep the dialog open, and
  `redirect_to(url, notice:)`. Such a block gets the records as a relation;
  one that only takes the records still gets an Array.
- Batch actions can `confirm` before running, and `show` decides who sees and
  may run them.
- `process` blocks of batch actions run in a view context, so route helpers
  work in them.

## 0.9.9

- A row action can `process` the record instead of linking somewhere, for
  small actions that don't need a controller of their own:
  `action(:activate) { process { |user| user.activate! } }`. It renders as a
  Turbo POST link (so it works in a table inside a host form) to a Mensa
  endpoint, which finds the record through the table's scope and its params,
  runs the block when the action's `show` allows it, and redirects back.
  `link_attributes` still apply, e.g. for a `turbo_confirm`.

## 0.9.8

- The export, save-view and rename-view dialogs are in the middle of the
  window again. A modal `<dialog>` is centred by the browser's
  `margin: auto`, which Tailwind v4's preflight resets to 0, so they showed
  at the top left; they now have `m-auto`.
- An export whose table can't be found (`NotImplementedError: No '…' table
  defined`, e.g. when the worker can't load the table's class) is marked
  failed. Before, that error, not a `StandardError`, slipped past the export
  job's `rescue` and left the export processing, its dialog preparing for
  good.

## 0.9.3

- A Mensa table can be rendered inside a host `<form>`, such as a tab on an
  edit page. Before, the save-view, rename-view and export dialogs (and the
  delete button of each export) rendered their own `<form>`s. HTML has no
  nested forms, so the outer form was closed early, its submit was silently
  blocked by Mensa's empty `required` inputs, and the export options were
  sent along with it. Mensa now renders no `<form>` elements, no `required`
  attributes and no controls that a host form submits.
- The save-view and rename-view dialogs confirm with their button or Enter in
  the name field. An empty name still shows the browser's validation message,
  now from the translatable `mensa.search.component.view_name_required` and
  `mensa.views.component.view_name_required` keys.
- **Behaviour change:** the export dialog's controls have a `form` attribute
  that matches no element and names that include the table id (e.g.
  `mensa-export-users-scope`), so they never belong to a host form and don't
  group with radios elsewhere on the page. Select them with
  `data-mensa-export-field="scope"` (or `export_format`, `repeat_mode`,
  `repeat`) instead of `name`.
- **Behaviour change:** the search input no longer has `name="search_query"`,
  and the `.mensa-table__export-dialog__delete-form` class is gone: an export
  is deleted with a plain `button.mensa-table__export-dialog__delete`.
- Group header aggregates of `bigint` columns no longer show a trailing `.0`
  (`3,000` instead of `3,000.0`). Postgres returns their SUM as `numeric`;
  whole numbers are now shown without decimals.
- A selected view survives a page reload when the default view has filters.
  Before, the table showed the selected view's rows, but the views dropdown
  and the filter pills still showed the default view.
- A view filter that the user changes (another value or operator) becomes a
  user filter: it's always shown, and the eye button disappears when no
  unchanged view filters remain. Before, a pill was a view filter as long as
  the view filtered on its column, so a changed filter could still be hidden.
- The views dropdown is positioned `fixed`, like the other popovers, so a
  table with few rows (or a host element with `overflow: hidden`) no longer
  clips it.

## 0.9.2

- The table tour no longer needs the `driver.js` npm package. Mensa now ships
  driver.js (1.10.1, MIT) itself in `app/components/mensa/table/driver.js` and
  imports it as `mensa/components/table/driver`, so host apps that bundle
  Mensa's JS with esbuild (jsbundling-rails) build again without adding
  anything. In 0.9.0 and 0.9.1 those builds failed with
  `Could not resolve "driver.js"`.
- driver.js is updated from 1.3.6 to 1.10.1; its CSS
  (`app/assets/stylesheets/mensa/driver.css`) is updated to the same version.
- The table tour has a dark mode. It follows the host app's Tailwind dark mode
  setting, like the rest of Mensa.
- The engine's importmap no longer pins `driver.js`. Host apps that import
  `driver.js` themselves need their own pin or npm package.

## 0.8.0

- **Behaviour change:** a column shows what was selected in SQL under its name
  (a database column, its `attribute` or an alias in the `scope`), and only
  calls a model method when it asks for one with `method`. Before, a model
  method with the same name as the column took its place, so
  `column(:contact) { attribute "concat_ws(...)" }` on a model with a
  `#contact` method showed the method's result. Columns that relied on a
  model method of their name need `method true`.
- `method true` calls the model method named after the column.
- The verifier warns about columns that are always empty: nothing is selected
  under their name and they have no `method` or `render`. When the model has a
  method of that name, it suggests `method true`.

## 0.7.4

- **Behaviour change:** the `matches` and `does_not_match` filters now do a
  case-insensitive "contains" (`ILIKE '%value%'`), the same way search does.
  Before, they passed the value to `LIKE` as it was, so `matches "LLC"` only
  found rows that were exactly `LLC`. The value is taken literally, so saved
  views that relied on typing `%` or `_` wildcards now match a literal `%` or
  `_`. `does_not_match` now also returns rows where the column is NULL.
  Attributes without a `type` are cast to text for the comparison.
- Search leaves out internal columns. They aren't shown, so a row found
  through one looked like it didn't match.

## 0.7.2

- The verifier's report only lists failures and warnings. `-v`/`--verbose` (or
  `VERBOSE=1`) on the rake tasks, or `result.to_s(verbose: true)`, lists every
  check, and the classes in `app/tables` that were skipped as they aren't Mensa
  tables.

## 0.7.0

- Filters only offer the operators that work for the column's type in SQL,
  picking one no longer raises. `matches`/`does_not_match` (`LIKE`) are only
  offered for string, text, citext and untyped attribute columns, so boolean,
  float, decimal, uuid, time and other columns no longer get them.
  `gt`/`gteq`/`lt`/`lteq` are only offered for number, date and time columns,
  so boolean, uuid and text columns no longer get them. json/jsonb columns only
  get `is_empty`/`isnt_empty` (and jsonb `is_duplicate`). Host apps no longer
  need to patch `Mensa::Filter#operators` or list `operators` per column to
  avoid these. An explicit `operators` list is used as given.
- Time columns use a time input, and a filter value that isn't a time matches
  nothing instead of raising.
- The verifier warns when an `attribute` has no `type` but its SQL isn't text,
  e.g. a boolean `EXISTS (...)`, and says which `type` to add.
- Columns a `column_order` doesn't list are kept and shown after the listed
  ones, instead of being dropped. Browser state or views saved before a column
  was added no longer hide that column (also from the column customizer),
  ignore filters and sorting on it, or leave its attribute unselected.
- The verifier checks column order and visibility: a reversed order, an order
  that lists only one column (like state saved before columns were added),
  hiding each column and hiding all of them, each rendered and exported.
- The verifier creates a custom view like a user saving the table's state
  would, without saving it, and validates, replays and exports it.
- The verifier confirms when it found no N+1 queries.

## 0.6.19

- `Mensa::Verifier` checks a table against the database: scope, column SQL,
  sorting, rendering, filters, search, CSV export, grouping/aggregates and
  views. Run it with `bin/rails "mensa:verify[table]"` / `mensa:verify_all`,
  or from tests after `require "mensa/testing"` with
  `assert_mensa_table_valid` or `be_a_valid_mensa_table`. Set defaults for
  its context with `config.verifier_context`.
- The verifier samples records from the first and last page and records with
  empty values, tries filters with invalid input, checks search, filters, sorting
  and grouping together, and warns about N+1 queries (with a fix) and slow
  queries. `strict: true` / `STRICT=1` makes warnings fail.
  `config.verifier_context` can return an array to verify tables in several
  contexts, `config.verifier_slow_query` sets when a query is slow.
- Columns without SQL (only a `render` block or a `method`, no `attribute` or
  database column) are no longer sortable or filterable by default, sorting or
  filtering on them produced invalid SQL. Use `sortable true` for a column whose
  name is an alias the scope selects, or a filter `scope` to filter it.
- Filters with a value their column's type can't hold (e.g. "abc" for a number,
  or an invalid date or uuid) match nothing instead of raising a database error.
- `Mensa::ExportJob.write_csv(io, table, rows)` writes a table's CSV export and
  `Mensa::ExportJob#generate_file(export)` generates an export's file without
  saving it.
- Exports of tables with a `csv` render block no longer fail: the export job
  renders with a view context of `config.base_controller`
  (`Mensa.offline_view_context`).
- Row actions without an `icon` show their title instead of raising.
- An unknown helper in a render block raises `NoMethodError` instead of
  `SystemStackError`. Only the app's `*_path`/`*_url` helpers are forwarded to
  `main_app`.
- Search leaves out columns with a `having` filter (aggregates), which broke the
  query.
- `is_duplicate` works for columns with a `having` filter.

## 0.6.16

- Custom filter `scope` blocks can take the operator as a second argument,
  e.g. `scope ->(value, operator) { ... }`, so they can handle `isnt`,
  `is_empty` and the other operators. Existing `->(value) { ... }` scopes keep
  working unchanged.

## 0.6.15

- Custom filter `scope` blocks now work. Applied filters are built from the
  column's `filter do ... end` definition (`scope`, `operators`, `multiple`,
  `collection`, `having`, ...) with the requested `value` and `operator`
  layered on top, and `Mensa::Filter#scope` returns the proc instead of
  calling it without arguments. Host apps can remove workarounds that patch
  `Mensa::Base#active_filters` or `Mensa::Filter#scope`.
- Only `value` and `operator` are taken from the request for applied filters;
  other filter options come from the column definition.
- Exports are refused (403) for tables with `exportable false`, instead of
  being created and failing in `Mensa::ExportJob`.

## 0.6.12

- Tables built with `params` (`table :name, params: {...}`) now work in filters,
  views, batch actions and exports. The params are sent to these endpoints as
  `params[...]` query parameters and stored on `Mensa::Export#config`, so
  `Mensa::ExportJob` (and recurring exports) rebuild the table with them.
  Host apps can remove their FiltersController, ExportsController and
  Table::Component patches for this.
- The export list, badge and Turbo stream are scoped per table params, so
  exports of e.g. two different queries on the same table are no longer mixed.
- Browser state (filters, search, order, column order, hidden columns) is
  stored per table params. Unknown column names in `column_order`,
  `hidden_columns`, `order` and `filters` are ignored instead of raising.
- The export completed callback is now `export_completed`, as documented in the
  generated initializer. The old `export_complete` name still works. Unknown
  callback names are logged as a warning.
- `selected_scope` only selects `id` when the relation has an `id` column.

## 0.2.4

- Renames the data column on table_views to config
- Adds descriptions to table view