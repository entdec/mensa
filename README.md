# Mensa

Fast and awesome tables, with pagination, sorting, filtering, batch processing, column hiding, column ordering and custom views.
It works with PostgreSQL, MySQL 8, MariaDB 10.2 and SQLite 3.25 or newer; fuzzy search needs PostgreSQL, see [Databases](#databases).

![table](./docs/table.png)
![filters](./docs/filters1.png)
![filters value](./docs/filters2.png)
![columns](./docs/columns.png)
![export](./docs/export.png)

Features:
- [x] Very fast
- [x] Row-links
- [x] Sorting
- [x] Filtering of multiple columns
- [X] Hide filter icon in case there are no filters
- [X] Column ordering
- [X] Editing of existing filters
- [X] View selection and exports per view
- [X] Multiple selection of rows and batch processing
- [x] Tables without headers (and without most of the above)
- [X] Search works on all table columns
- [X] Exports can be scheduled to run recurring (daily/weekly/monthly/quarterly/bi-yearly/yearly)
      You will have to bring your own mailer, see configuration for details.
- [X] Grouping rows by a column, with collapsible groups and count/sum/min/max per group
- [X] Trees of rows, folding and paged by whole branches
- [X] Editing in cells, and keyboard commands on the selected row
- [X] A pane beside the rows, to draw against them
- [X] Sheets: a spreadsheet-like form field, with paste from Excel, undo and extra columns

## Usage

Add tables in your app/tables folder, inheriting from ApplicationTable.
This in turn should inherit from Mensa::Base. A table's definition is its
class body (`model User`, `column :name`, ...). The older `definition do ... end`
around it still works, but is deprecated.

You can give columns an arbitrary name, it can match the database column, translations will be taken from `activerecord.attributes.<model>.<column>`:

```yaml
en: 
  activerecord:
    attributes:
      user:
        name: Full name
```

```ruby
class UserTable < ApplicationTable
  model User # implicit from name

  order name: :desc

  column(:name) do
    filter
  end

  column(:nr_of_roles) do
    attribute "roles_count" # We use a database column here
  end

  # Customize how a cell looks. Each cell is wrapped in a <td>, unless the html
  # block returns its own td, so you can style the td itself.
  column(:state) do
    render do
      html do |user|
        content_tag(:td, user.human_state_name, class: "state state--#{user.state}")
      end
    end
  end

  # You can add one or more actions to a row
  action :delete do
    title "Delete row"
    link { |user| user_path(user) }
    icon "fa-regular fa-trash"
    # You could also give it a block, which takes the record as an argument, to choose icons dynamically
    # icon { |product| product.inventory? ? "fal fa-shelves" : "fal fa-shelves-empty" }
    link_attributes data: {"turbo-confirm": "Are you sure you want to delete the user?", "turbo-method": :delete}
    show ->(user) { true }
  end

  # Or run a bit of code with the record, without a controller of your own.
  # Mensa POSTs to its own endpoint, which finds the record through the table's
  # scope (and only runs the action when `show` allows it), then redirects back.
  action :activate do
    title "Activate"
    icon "fa-regular fa-check"
    show ->(user) { !user.active? }
    process do |user|
      user.activate!
    end
  end

  link { |user| edit_user_path(user) }

  show_header true
  view_columns_ordering false # Disabled for now

  # Add system views
  # Mensa will always create a systemview (:default) with name 'All' showing all records. 
  # If you want to rename it, for example because you don't show all records in your default scope, or override it with filters, add it and give it a name like below.
  view :default do
    name "Default"
    description "Some descriptive text"
  end
  view :concept do
    name "Concept"
    filter :state do
      operator :is
      value "concept"
    end
  end
  
  batch :confirm do
    description "Confirm users"
    process do |records|
      ConfirmUsersJob.perform_later(records.to_a)
    end
  end

  # Give a batch action a form and Mensa shows it in a dialog first, see
  # "Batch actions" below
  batch :archive do
    title "Archive"
    form "users/archive_form"
    show { |table| table.current_user.admin? }
    process do |users, batch|
      reason = batch.params[:reason]
      next batch.errors.add(:reason, :blank) if reason.blank?

      users.update_all(archived_reason: reason)
      batch.redirect_to users_path, notice: "#{batch.count} users archived"
    end
  end

  scope do
    User.all
  end
end
```

You can show your tables on the page using the following:

```erb
<%= table :users %>
```

#### Composing views

Views often share filters. Define the shared part once with `partial` and `include` it in the views that need it.
An include acts as if the partial's contents were written there, so what follows it overrides it, e.g. a filter on the same column.
A partial can contain anything a view can (filters, `hidden_columns`, `column_order`, `group_by`, ...) and must be defined before the views that include it.

```ruby
partial :open do
  filter :state do
    operator :isnt
    value ["completed", "cancelled"]
  end
end

view :default do
  include :open
end

view :sales_orders do
  name -> { Orders::SalesOrder.model_name.human(count: 2) }
  include :open
  filter :type do
    operator :is
    value "Orders::SalesOrder"
  end
end
```

`include` also takes a block, so a plain Ruby constant works too:

```ruby
OPEN = proc do
  filter :state do
    operator :isnt
    value ["completed", "cancelled"]
  end
end

view :default do
  include OPEN
end
```

#### Custom views

Custom views are views not defined by the developer (SystemViews) but by the end-user by adding/removing filters.
When you enable these, they are stored in the database and can be used across sessions, by the user who created them.

### Column values

A column shows what was selected in SQL under its name: the database column of
the model, its `attribute`, or an alias your table's `scope` selects. Methods of
the model are never called, unless the column asks for one with `method`, so a
model method with the same name as the column doesn't take its place:

```ruby
column(:contact) do                 # shows the concat_ws, even if the model has a #contact method
  attribute "concat_ws(', ', contacts.last_name, contacts.first_name)"
end
column(:full_name) do               # calls user.to_s
  method :to_s
end
column(:customer) do                # calls user.customer
  method true
end
```

Calling methods is slow, it happens for each row, and select what those methods
need with `internal` columns, as Mensa only selects the table's columns.

### Dates and times

A date or time column is shown with `I18n.l` in its format, `:long` by
default, in its time zone (`Time.zone` by default):

```ruby
column(:starts_on) { format :short }
column(:created_at) do
  format :short do
    time_zone { "Europe/Amsterdam" }
  end
end
```

`format :relative` shows how long ago (or ahead) it is, "about 3 hours ago",
"in 2 days", and for a date "Today", "Yesterday", "3 days ago". Further off
than its `within` (a week by default) it shows the date, "15 Nov", with the
year when it isn't this one's. The cell holds a `<time>` with the time itself
in its `datetime` and its title; a CSV export has the time itself.

```ruby
column(:updated_at) do
  format :relative do
    within { 2.days }
  end
end
```

Columns without a format of their own take their name's from
`config.column_formats`, so every table's `created_at` and `updated_at` can be
relative:

```ruby
Mensa.setup do |config|
  config.column_formats = {created_at: :relative, updated_at: :relative}
end
```

### Sortable and filterable columns

Sorting and filtering happen in SQL, so whether a column can be sorted or filtered
depends on whether it has SQL: a database column of the model, or an `attribute`.

- **Columns with SQL** are sortable and filterable by default. Turn that off with
  `sortable false` or `filter false`.
- **Columns without SQL**, which only show something with a `render` block or a
  `method`, are *not* sortable or filterable by default. Their headers have no sort
  link, they aren't offered in the filter menu, and sorting or filtering on them
  from a URL or saved state is ignored.

```ruby
column(:email)                      # sortable and filterable
column(:customer_name) do           # sortable and filterable, it has SQL
  attribute "customers.name"
end
column(:avatar) do                  # render only: not sortable, not filterable
  render do
    html { |user| image_tag(user.avatar_url) }
  end
end
```

To make a column without SQL filterable, give its filter a `scope` (see "Custom
filter scopes" below). Add `sortable true` only when its name can be sorted on in
SQL, e.g. an alias your table's `scope` selects:

```ruby
column(:orders_count) do
  sortable true # ORDER BY orders_count, selected in the scope below
end

scope { User.left_joins(:orders).group(:id).select("users.*, COUNT(orders.id) AS orders_count") }
```

Better still, give such a column an `attribute`, so it's sortable and filterable.

### Filters

Columns with SQL are filterable (see above). Use `filter` to configure how. By
default Mensa compares the column's attribute with the chosen value, using
operators that fit the column type. The filter block takes these options:

```ruby
column(:role) do
  filter do
    collection -> { User::ROLES }  # Values to choose from (array or proc)
    multiple true                  # Allow choosing several values
    operators [:is, :isnt]         # Limit the operators users can pick
    operator :isnt                 # Default operator
    having true                    # Filter with HAVING, for aggregate attributes
  end
end
```

The operators are `is`, `isnt`, `matches`, `does_not_match`, `gt`, `gteq`, `lt`,
`lteq`, `between`, `is_duplicate`, `is_current`, `is_empty` and `isnt_empty`. Without an
`operators` list, a column gets the ones that work for its type in SQL:

| Column type | Operators besides `is_duplicate`, `is_empty` and `isnt_empty` |
|---|---|
| string, text, citext, or an `attribute` without `type` | `is`, `isnt`, `matches`, `does_not_match` |
| integer, float, decimal, time | `is`, `isnt`, `gt`, `gteq`, `lt`, `lteq`, `between` |
| date, datetime | `gt`, `gteq`, `lt`, `lteq`, `between` |
| boolean, uuid, enums and other types | `is`, `isnt` |
| jsonb, json | none (json also has no `is_duplicate`) |

`matches` finds rows where the column contains the value anywhere, ignoring case
(`ILIKE '%value%'`), and `does_not_match` finds the others, including rows where the
column is empty (NULL). The value is taken literally: `%`, `_` and `\` are matched as
characters, not as wildcards. A blank value matches only empty strings.

`between` takes the range as `[from, to]` and includes both ends. A blank end leaves
that side open, so `["2026-01-01", ""]` finds everything from 1 January 2026 on. In
the filter popover it shows a second input for the end of the range, and the pill reads
e.g. "Created at between 2026-01-01 and 2026-03-31".

`matches`, `does_not_match` and `between` are left out when the filter has a `collection`, and
`is_current` is only offered when `Current` has a method named after the column.

Mensa reads the type from the database column. Give an `attribute` that isn't text a
`type`, otherwise it's treated as text and gets the text operators:

```ruby
column(:has_orders) do
  attribute "EXISTS (SELECT 1 FROM orders WHERE orders.user_id = users.id)"
  type :boolean
end
```

An `operators` list is used as given, also when it lists operators the type can't run.

#### Custom filter scopes

When comparing the attribute isn't enough, give the filter a `scope`. It runs on the
table's scope and receives the chosen value, an array when `multiple` is set:

```ruby
column(:account_names) do
  attribute %((SELECT STRING_AGG(accounts.name, ', ') FROM accounts WHERE accounts.id = ANY(containers.account_ids)))
  filter do
    collection -> { Account.order(:name).pluck(:name) }
    multiple true
    operators [:is]
    scope ->(value) { where("containers.account_ids && ARRAY[:ids]::uuid[]", ids: Account.where(name: Array(value)).pluck(:id)) }
  end
end
```

To support more operators, accept the operator (a symbol) as a second argument:

```ruby
filter do
  operators [:is, :isnt, :is_empty]
  scope ->(value, operator) {
    case operator
    when :isnt then where.not(account_id: value)
    when :is_empty then where(account_id: nil)
    else where(account_id: value)
    end
  }
end
```

### Grouping

Rows can be shown in groups, each with a header that shows the group's value and
number of rows, and that collapses the group when clicked. Mark the columns users
may group by with `groupable`, and the aggregates they may choose per column with
`aggregates` (any of `:count`, `:sum`, `:min` and `:max`). Users pick both from the
group button in the control bar; their choice is remembered and saved with custom views.

```ruby
column(:status) do
  groupable true
end

column(:amount) do
  aggregates :sum, :min, :max
end

# Optional defaults, also possible per view
group_by :status
aggregates amount: :sum
```

Both need an SQL attribute: a database column, or an `attribute` expression. Rows are
sorted by the group column first (in the direction it is sorted, ascending otherwise),
then by the chosen order. Counts and aggregates are calculated with SQL `GROUP BY` over
all filtered rows, so they cover the whole group, also when it continues on the next page.

### Trees

Rows that make a hierarchy, such as accounts and their sub-accounts,
categories, or an org chart, can be shown as a tree: give the table the column
that points to a row's parent, and optionally the one that orders siblings
(else they're ordered by primary key).

```ruby
class AccountsTable < ApplicationTable
  tree parent: :parent_id, position: :position

  column(:name)
  column(:code)
end
```

Rows come depth first, each right after its parent. The first column is
indented by the row's depth, with a toggle to fold a row's children away;
what's folded is remembered in the browser per table. A search or filter shows
the rows that match and their ancestors, so a match is never out of context;
the ancestors that don't match themselves are dimmed
(`mensa-table__row--context`). A tree is in its own order, so its columns
aren't sortable, and it isn't grouped.

A page holds whole top-level subtrees, as many as fit in `tree_page_size` rows
(200), so a branch is never split over pages. A top-level subtree larger than
that is a page of its own; it isn't split further by its children.

Each row is placed by one recursive query over the table's scope, which gives
it its depth (`row.depth`), whether it has children shown (`row.children?`) and
whether it's there only for a match below it (`row.context?`). A row whose
parent isn't in the scope is at the top.

### Editing in cells

A column's cells can be edited in place. Mark the column `editable`, and give
the table an `update` block that saves a value: it gets the record, the
column's name and the value, and returns true, or the errors (a string or an
array) to show at the cell.

```ruby
column(:name) do
  editable true
end

column(:kind) do
  editable do
    as :select                              # :text, :number, :date, :time or :select
    collection { Account.kinds }            # a select's [[label, value], ...]
    show ->(account) { !account.locked? }   # which records' cells may be edited
    value { |account| account.kind }        # the input's value, when it isn't the one shown
  end
end

update do |account, column, value|
  account.update(column => value) || account.errors.full_messages
end
```

The input is chosen by the column's type when `as` isn't given. Mensa saves
with `PATCH /tables/:table_id/rows/:id` (`column`, `value` and the table's
state), finding the record through the table's scope and only for a cell that
may be edited, then renders the rows again, as a change may change other rows
too. The `update` block runs in a view context; authorize in it as you would in
a controller.

### Keyboard commands

A table with editable cells or commands has a selected cell. Clicking a cell
selects it (an editable one isn't followed as the row's link); the arrows,
Home and End move it; Enter, F2 or typing edits it; while editing, Enter saves,
Escape cancels, and Tab and Shift+Tab save and go on to the next or previous
editable cell.

A command does something to the selected row with a key, such as moving rows
in a hierarchy:

```ruby
command :indent do
  key "Tab"
  process { |account| account.indent! }
end

command :move_up do
  key "Alt+Shift+ArrowUp"
  show ->(account) { account.position.positive? }
  process { |account| account.move_up! }
end

command :add_below do
  key "Ctrl+Enter"
  edit true          # edit the selected row's first editable cell afterwards
  process { |account| account.add_below! }   # returns the row to select
end
```

A key is its modifiers (`Ctrl`, which is also Cmd on macOS, `Alt`, `Shift`)
and the key's name as the browser gives it (`Tab`, `Enter`, `Delete`,
`ArrowUp`, `a`). A command's key wins over Mensa's own keys, but not while a
cell is edited. Mensa runs it with `POST /tables/:table_id/commands/:name/:record_id`,
finding the record through the table's scope and only when `show` allows it,
then renders the rows again with the row `process` returns selected (the
record itself when it returns something else). `process` runs in a view
context.

### A pane beside the rows

`table :accounts, pane: true` leaves room to the right of the rows, for
something drawn against them, such as bars or a timeline. The rows keep their
width and the pane (`.mensa-table__pane`) takes the rest; both scroll with the
page. After the rows are rendered, folded or resized, the table's element sends
`mensa:rows`:

```js
document.addEventListener("mensa:rows", (event) => {
  const { table, rows, headerHeight } = event.detail
  // rows: [{ id, top, height, depth, hidden }], top in pixels from the top of
  // the rows' table, header included; a hidden (folded) row has top null
  const pane = event.target.querySelector(".mensa-table__pane")
})
```

Each row's `tr` has `data-mensa-id`, and in a tree `data-mensa-depth`.

The dummy app's chart of accounts (`/accounts`) shows all of these together.

### Stepping through records

A record's page can link to the previous and next record of the table it was
opened from, in that table's order and with its filters, search and view.
Include `Mensa::TableNavigation` in the controller of the page the table's
`link` leads to:

```ruby
class CustomersController < ApplicationController
  include Mensa::TableNavigation

  before_action :set_customer, only: %i[show edit]
  before_action :set_navigation, only: %i[show edit]

  private

  def set_navigation
    table = traversed_mensa_table(:customers)
    @navigation_params = mensa_navigation_params
    @previous_customer = table.previous_record(@customer)
    @next_customer = table.next_record(@customer)
  end
end
```

```erb
<%= link_to "Previous", customer_path(@previous_customer, @navigation_params) if @previous_customer %>
<%= link_to "Next", customer_path(@next_customer, @navigation_params) if @next_customer %>
```

The table's rows then link with its state in the query string, which
`traversed_mensa_table` builds the table again from; `previous_record` and
`next_record` ignore pagination and return `nil` at either end, or when the
record isn't among the table's rows. Pass
`mensa_navigation_params` on to the previous and next links so the page after
keeps stepping through the same table. Mensa finds the controller through the
app's routes, so rows that link to a page whose controller doesn't include the
concern keep short links.

### Until the rows arrive

A table's rows come in a request of their own, as what it shows (its view,
filters, order and columns) is kept in the browser. Until they arrive the
table shows a placeholder: its columns' names over rows of grey bars, so the
page has the table's shape and doesn't jump when the rows come. The browser
remembers how many rows each table had, and the placeholder has that many
the next time (ten the first time).

The placeholder isn't a `<table>`: it's hidden from screen readers and can't
be clicked, and tests or scripts that wait for `tbody tr` don't find it. Its
header is the table's default columns, so someone who rearranged or hid
columns sees their own once the rows arrive. The bars' shimmer stops for
`prefers-reduced-motion`. To leave the table empty until its rows arrive:

```ruby
Mensa.configure do |config|
  config.placeholder = false
end
```

The dummy app's `/slow_users` takes a second to load, to see it.

### Fast

Mensa selects only the data it needs, based on the columns. Sometimes it needs additional columns to do it's work, but you don't want them displayed. This can be done by adding `internal true` to the column definition, or shorter: use `internal` instead. If your table scope joins an association, Mensa also auto-adds the foreign key column as internal when it is needed.

```ruby
internal :born_on
column :age do
  attribute "EXTRACT(YEAR FROM AGE(born_on))::int" # here born_on is used internally, so we ned to select is
end
```

A `show` (of an editable cell, a command or an action) is called for every
row, so one that queries, such as `account.children.none?`, queries once per
row. Select the answer with the rows instead, as an internal column:

```ruby
internal :has_children do
  attribute "EXISTS (SELECT 1 FROM accounts children WHERE children.parent_id = accounts.id)"
end

command :delete do
  show ->(account) { account.has_attribute?(:has_children) ? !account.has_children : account.children.none? }
end
```

The fallback is for when Mensa finds the record itself, to run a command or
save an edit: it's found by the table's scope, without the table's columns.
In a tree, `Row#children?` only says whether a row has children shown, so a
filter can hide them; that's not enough to know whether one may be deleted.
The dummy app's `AccountsTable` does this.

Each page counts the rows the table shows, for its total and its last page.
On a large or much joined table counting can take longer than the page
itself. A table that doesn't need its total doesn't count:

```ruby
class EventsTable < Mensa::Base
  model Event
  count false
end
```

Its pages show "1-20" without "of 1,234,567", and a next page while there
are more rows: a page fetches one row more than it shows. Batch actions then
work on the rows selected, not on all rows matching. Mensa logs a table whose
count takes `Mensa.config.slow_count` seconds or more (0.5 by default, `nil`
logs none), once per table, as one to give `count false`:

```
Mensa: counting the rows of EventsTable took 1.84 s (Mensa.config.slow_count is 0.5 s). With `count false` in its definition its pages aren't counted: no total, a next page while there are more rows. Logged once per table.
```

A tree pages by whole branches and always counts them.

## Sheets

A sheet is a spreadsheet-like editor that is a form field: the user edits rows
and columns of values, and the form submits the whole sheet as JSON. There's
no endpoint or class behind it: the page decides when to save, and an error
comes back by rendering the form again.

```erb
<%= form_with model: @list do |f| %>
  <%= sheet f, :sheet,
        columns: [
          {key: "question", label: "Question", type: :text, required: true},
          {key: "price", label: "Price", type: :number},
          {key: "category", label: "Category", type: :choice, options: ["General", "Payments"]}
        ] + @list.sheet_extras,                # the extra columns saved before, see below
        rows: @list.rows,                      # [{"id" => "1", "question" => "…", "price" => 12.5}, …]
        extra_columns: true,                   # the user may add columns
        extra_types: [:text, :number, :date],  # of these types
        errors: @list.sheet_errors,            # {"row id" => {"column key" => "message"}}
        label: "Questions", height: "24rem" %>
<% end %>
```

`sheet(form, attribute, **options)`, or `sheet(name: "list[sheet]", **options)`
without a form builder, renders a `<mensa-sheet>` element and the hidden input
the form submits. The options:

- `columns:` the known columns, each `key:`, `label:`, `type:` and optionally
  `required:` (an empty cell in a filled row is marked), `readonly:` (shown,
  not edited) and `options:` for a `choice` (values, or `[value, label]`
  pairs).
- `rows:` hashes with an `id` and a value per column key, as typed values:
  numbers, ISO dates (`"2026-12-31"`), booleans, a choice's value; not text
  as a locale writes it.
- `rows_url:` a URL the sheet fetches its rows from instead of having them in
  the page, for sheets of many rows. It answers JSON,
  `{"rows": [[id, value, …]], "errors": {"row id": {"column key": "message"}}}`:
  each row an array, its id and then its values in the order of `columns:`
  (`null` for none), `errors` as for `errors:` (optional). The errors come
  with the rows: `rows_url:` with `rows:` or `errors:` raises
  `ArgumentError`. The sheet says it's loading (`aria-busy="true"`) and
  dispatches a bubbling `mensa:sheet-loaded` when it has drawn the rows. If
  the request fails, or a row doesn't have one value per column after its id,
  the sheet says the rows couldn't be loaded and its input stays empty:
  submitted, `Mensa::Sheet.parse` raises `Invalid`.
  The URL may answer with JSON lines instead (a `Content-Type` with
  `ndjson`, such as `application/x-ndjson`), which the sheet reads as they
  arrive: an optional first line `{"total": 400000}` (the number of rows
  that follow, counted in the transaction that reads them: a stream ending
  with fewer broke off), then lines
  `{"rows": [[id, value, …], …], "errors": {…}}` (`errors` optional per line,
  for that line's rows); a line with neither `rows` nor a numeric `total`
  (another key, `{"total": null}`) is skipped, a line that isn't JSON fails
  the load. The sheet is drawn, and can be edited, from the first
  line with rows; each later line's rows are added at the end (as rows given:
  not undone, their changes tracked as the others'), with a counter under the
  grid, "Loading rows… 120,000 of 400,000" (or "120,000 rows" without a
  total), until the last is in. `element.loading` is true while rows are read;
  after each line a bubbling `mensa:sheet-rows` (`detail: {loaded, total}`,
  `loaded` the rows received so far, whatever rows the user inserted or
  deleted meanwhile, `total` null when not given) tells the page how many are
  in, and `mensa:sheet-loaded` follows the last. Until then filters and
  sorting are off (their menu items disabled, "Rows with errors" not shown,
  `element.filterErrors(on)` kept for after the last line), as is changing an
  extra column's type (the rows still to come would keep the old type's
  values); `filter_errors: true` applies after the last line, or, when a cell
  is being typed in then, once its field closes. The empty row below the
  last isn't shown, and a paste past the rows loaded is cut off there (what
  didn't fit is said). With `submit: :changes` a save sends the changes made
  so far; with the whole sheet the input stays empty until the last row is in,
  so an early save is refused by `parse`. A load that breaks off partway, or
  ends with fewer rows than its `total`, says
  the rows couldn't be loaded, under the rows that came: they stay, can be
  edited and, with `submit: :changes`, saved; the whole sheet's input stays
  empty, and filters and sorting stay off (sorting some of the rows would
  give an order of only those). Rows can be moved while they load and after
  a load that broke off, so the `order` of `submit: :changes` (below) then
  has only the ids of the rows received, in their new order: the rows that
  didn't arrive aren't in it, and where they go is for the app to decide (or
  to refuse such an order).
- `frozen: true` on a column keeps it in view, right of the row numbers,
  while the sheet scrolls sideways. Frozen columns are the first ones:
  `columns:` with a frozen column after an unfrozen one raises
  `ArgumentError`. The column menu doesn't move or insert a column into or
  out of them. An extra column may be frozen too.
- `hint:` and `class_name:` on a column: the hint is its header's `title`,
  the class goes on its header and every cell. The page can set them as well,
  on any column, with `element.setColumn(key, {hint, className})` (`null`
  clears one). The sheet tells the page its columns with a bubbling
  `mensa:sheet-columns` (`detail.columns`: `[{key, label, type, extra}]`)
  once it has drawn (after the rows load, with `rows_url:`) and after every
  column added, renamed, retyped, moved or deleted, undo and redo included.
  `element.columns()` returns the same list at any time: read it once after
  attaching a listener, which may be after the first event. A page can mark
  columns by their labels in its listener: it's told again when a label
  changes. Hint and class aren't submitted.
- `extra_columns:` (default false) lets the user add, rename, retype and
  delete columns of their own; `extra_types:` (default `[:text]`) are the
  types they may choose. Known columns can be moved, never deleted, renamed or
  retyped. A column given with `extra: true` is an extra column: give back the
  extra columns `parse` returned (or you stored) with the rows, or they and
  their values are gone on the next save.
  With `columns: []` every column is the user's: the sheet starts with one
  ("Column 1") to rename and add to. A sheet always keeps one column, so the
  last can't be deleted.
- `submit:` `:sheet` (default) submits the whole sheet; `:changes` only what
  changed since the rows were given (see "Submitting only the changes"), for
  sheets of many rows. Every row given needs an `id` then.
- `sortable:` (default true) lets rows be dragged and sorted by a column.
- `errors:` as below, `label:` the grid's accessible name (by default the
  attribute's name) and `height:` a CSS length for the sheet's height.
- `filter_errors:` (default false) starts the sheet showing only the rows with
  errors (see "Filters"); the page does the same with
  `element.filterErrors(on)`.

Types are `text`, `long_text` (its first line is shown, edited in a larger
field; Enter is a new line, Cmd/Ctrl+Enter saves), `number` (a decimal comma
or point), `date` (written as the locale does: day first in `nl`, month first
in other locales; submitted as an ISO date), `choice`, `boolean` (a check;
Space toggles) and the name of an editor you register. A value that doesn't fit its type is kept as the string typed and
marked, never dropped. Formulas aren't supported: a cell starting with `=` is
text.

### What comes back

The hidden input holds, after every change, the whole sheet:

```json
{
  "columns": [
    {"key": "question", "label": "Question", "type": "text"},
    {"key": "note", "label": "Note", "type": "text", "extra": true}
  ],
  "rows": [{"id": "r_8f2k1", "question": "…", "note": "…"}]
}
```

Read it back with `Mensa::Sheet.parse`, which checks the shape and the
columns only: that the known columns are all there by key and type (their
label is the declared one), and that extra columns are allowed, of an allowed
type and keyed with lower case letters, digits and underscores. It returns
`columns` and `rows` (hashes), or raises `Mensa::Sheet::Invalid`. The values
aren't checked: whether they fit their type, a readonly column left as it was
and a required cell filled in are the app's to validate.

```ruby
data = Mensa::Sheet.parse(params.dig(:list, :sheet),
  columns: QUESTION_COLUMNS, extra_columns: true, extra_types: [:text, :number, :date])
data.rows # [{"id" => "r_8f2k1", "question" => "…"}, …]

# Stored, to render the sheet again with its extra columns
@list.update(sheet_extras: data.columns.select(&:extra).map(&:to_h), rows: data.rows)
```

#### Submitting only the changes

With `submit: :changes` the input holds the columns and what changed since
the rows were given, so a sheet of hundreds of thousands of rows saves what was
edited:

```json
{
  "columns": [{"key": "question", "label": "Question", "type": "text"}],
  "changed": {"2": {"id": "2", "question": "…"}},
  "added": [{"id": "r_8f2k1", "question": "…", "after": "2"}],
  "removed": ["3"],
  "order": null
}
```

`changed` has the whole row of each given row that differs (by its id),
`added` the new rows (empty ones are left out), each with `after`, the id of
the row before it (null at the top), `removed` the ids of deleted rows and
`order` the ids of the rows given, in their new order, when they were moved
(else null). Read it with `Mensa::Sheet.parse_changes`, which checks the
columns as `parse` does and the shape of the rest, and returns `columns`,
`changed` (a hash by id), `added`, `removed` and `order`, or raises
`Mensa::Sheet::Invalid`. Whether the ids are rows of yours is for the app to
check.

```ruby
changes = Mensa::Sheet.parse_changes(params.dig(:list, :sheet), columns: QUESTION_COLUMNS)
changes.changed.each { |id, row| list.rows.find(id).update!(row.except("id")) }
list.rows.where(id: changes.removed).destroy_all
```

Render the sheet again with the columns and rows `parse` returned (or you
stored), so extra columns stay: `columns:` and `parse(columns:)` take the
known columns and the extra ones (`extra: true`), as hashes or as the
columns `parse` returned. A declared extra column may be renamed, retyped
(within `extra_types`) or deleted like any other.

- Rows' ids come back as strings, whatever they were given as; a row given
  without one gets one in the browser. Empty trailing rows are left out.
- The keys of a row that aren't columns are left out.
- Numbers come as numbers, dates as ISO dates, yes/no as booleans, a choice as
  its value.
- The hidden input fires a bubbling `change` event after each change, for an
  app's unsaved-changes tracking.
- The input is written when the form's `submit` event fires, so use
  `form.requestSubmit()`: a programmatic `form.submit()` fires no event and
  may miss the last 150 ms of edits.
- `element.flush()` does what the submit does, for a page that reads the
  input (or sends the form) itself: a cell being edited is saved, and the
  input is written now. Before the rows of `rows_url:` are there it does
  nothing: the input stays empty (with the whole sheet, until the last line
  of JSON lines is in).
- A page restored from Turbo's cache rebuilds the sheet from the server's
  data, not from what was edited.

### Keys

The arrows, Home and End move the selected cell; Shift with the arrows (or
dragging, or Shift-click) selects a range, and clicking a column's header or a
row's number selects all of it (Ctrl+Space the selected cell's column). An
extra column is renamed in its header: double-click it, or press F2 on the
selected column; Enter, Tab or clicking elsewhere saves, Escape cancels.
Enter, F2 or typing edits a cell: Enter saves
and goes down, Tab right (and on to the next row, wrapping), Escape cancels.
Delete and Backspace clear the range. Cmd/Ctrl+C, X and V copy, cut and paste
tab-separated text (from and to Excel, Numbers or Google Sheets), adding rows
(and, with `extra_columns`, columns) as needed; one value pasted over a range
fills it. Cmd/Ctrl+Z undoes, Shift+Cmd/Ctrl+Z or Ctrl+Y redoes. Shift+F10 or
the context menu key opens the menu of the selected row or column, which has
the other actions (a column's has "Filter…"). Typing in the empty row below
the last adds a row. Columns' widths are dragged at their edge and kept in the
browser. While rows are filtered, the keys, copy, paste, fill and Delete act on
the rows shown.

### Errors

The app's `errors:` are `{"<row id>" => {"<column key>" => "message",
"_row" => "message"}}`. A cell's error marks the cell, shows its message on
hover and is in its accessible description; a `_row` error marks the row's
number. A row with an error is tinted red across
(`mensa-sheet__row--error`). An error stays until its cell's value (for
`_row`, any of the row's values) changes. Errors never block submitting, nor
do the sheet's own marks (a value that doesn't fit, a required cell left
empty).

### Filters

A sheet filters its rows as a spreadsheet does. A column's menu has
"Filter…": the column's values as shown (the most common first, empty ones as
"(Empty)"), each with a check box, and a search field over them; only rows
whose value is checked are shown. A column with very many values lists the
500 most common, the search finds the others. While some row has an error,
"Rows with errors" above the sheet shows only the rows with an error then.
Conditions combine: a row is shown when it matches all of them. A filtered
column's header has a mark; "Clear filters", in its menu and above the sheet,
shows every row again.

A filter is applied when it's set: a row edited afterwards stays shown (a
fixed row with the errors filter too), and a row added is shown, until a
filter is set again. While filtered the selection, keys, copy, paste, fill and
Delete act on the rows shown, rows pasted past the last shown or typed in the
empty row are added after it, and undo and redo work across filtering. Row
numbers are the rows' places in the sheet.

Filters are a view, like the selection: they're not submitted, nor kept in
the browser. The page sets the errors filter with `filter_errors: true`, or
on the element:

```js
document.querySelector("mensa-sheet").filterErrors(true) // false shows all rows again
```

### Editors of your own

```js
import { registerSheetEditor } from "mensa/sheet"

registerSheetEditor("image", {
  render(value) { /* an element or a string for the cell */ },
  edit(value, cell, typed) { /* resolves with the new value, or null to cancel */ return promise },
  paste(text) { /* a pasted string to a value, or undefined to refuse */ },
  text(value) { /* the value as copied */ },
  typing: true // optional: typing in a selected cell starts edit
})
```

Enter, F2 and a double click start `edit` with `typed` null. With `typing:
true`, typing a character in a selected cell starts it too, with `typed` the
character, which replaces the value (as in the built-in fields); without it,
typing doesn't edit the cell.

A column of type `image` then uses it; registered after the sheet is shown,
the sheet draws again. Unregistered, the value shows as text and isn't
edited.

## Development

### Coding

- Checkout this repo
- Setup your direnv, add the following to your `mise.toml`:

  ```
  [tools]
  node = "24"
  ruby = "3.4.7"
  
  [env]
  RUBY_VERSION="3.4.7"
  ```

- Run `direnv allow`
- Run `overmind s`

### Development environments

See [de](https://github.com/tdegrunt/de#readme).

Next to the dummy app's PostgreSQL, the environment has a MySQL 8.4
(`MYSQL_URL`) and a MariaDB 11.4 (`MARIADB_URL`). `bin/rails test` runs the
shared tests of `test/adapters/adapter_examples.rb` against them
(`mysql_test.rb`, `mariadb_test.rb`) and against SQLite in memory
(`sqlite_test.rb`), see [Databases](#databases). Without `MYSQL_URL` or
`MARIADB_URL` those tests don't run.

### Docs

Using the following in your view will render Mensa::Table::Component
```erb
<%= table :users %>
```

## Installation

Add this line to your application's Gemfile:

```ruby
gem "mensa"
```

And then execute:

```bash
$ bundle
```

Or install it yourself as:

```bash
$ gem install mensa
```

Always use `bundle` to install the gem. Next use the install generator to install migrations, add an initializer and do other setup:

```bash
$ rails g mensa:install
$ rails mensa:install:migrations
```

### Databases

Mensa writes some SQL of its own: for search, filters, sorting rows without a
value last, trees and exports. What differs between databases is in an adapter
per database, `Mensa::Adapters::Postgresql`, `Mysql`, `Mariadb` and `Sqlite`, picked by
the connection of a table's model, so tables on models in other databases
each get theirs.

|  | PostgreSQL | MySQL 8+ | MariaDB 10.2+ | SQLite 3.25+ |
|---|---|---|---|---|
| Search, filters, sorting, grouping, trees, exports | yes | yes | yes | yes |
| Fuzzy search (`config.search = :fuzzy`) | yes, with the `pg_trgm` extension | no, basic search instead | no, basic search instead | no, basic search instead |
| Ignoring case in search and `matches` | yes | yes | yes | ASCII letters only |
| Mensa's tables' ids and settings | `uuid`, `jsonb` | text ids Mensa makes, `json` | text ids Mensa makes, `json` (text with a check) | text ids Mensa makes, `json` |
| Tested | the whole suite, browser tests too | Mensa's own SQL, against MySQL 8.4 | Mensa's own SQL, against MariaDB 11.4 | Mensa's own SQL, in memory |

PostgreSQL is what the dummy app and so every test runs on. For MySQL,
MariaDB and SQLite the tests run what differs between the databases (search,
filters, sorting rows without a value last, grouping, trees and their pages,
exports' JSON and Mensa's migrations) against a real database, the same tests
for each (`test/adapters`). MariaDB's JSON is text, so it compares JSON
values with `JSON_CONTAINS` both ways rather than MySQL's `CAST(... AS JSON)`.
The oldest versions in the table are what the SQL needs (recursive queries,
window functions), not what's tested. On MySQL and MariaDB, sorting a scope
that uses `DISTINCT` on a column it doesn't select may fail: rows without a
value are sorted last with an `IS NULL` term, which they then want selected.

The migrations give the `user` references the type of your `users` table's
id. Add the gem of your database (`pg`, `mysql2` or `trilogy`, `sqlite3`) to
your app, Mensa doesn't bring one.

Next you can run the generator to generate a table:

```bash
$ rails g mensa:table:generate <model_name>
```

### Table params

A table can be built with extra params, for example when its scope or columns
depend on a record:

```erb
<%= table :query_results, params: {query_id: @query.id} %>
```

They are available as `params` inside the table (e.g. `params[:query_id]`) and
are sent along whenever Mensa rebuilds the table: paging, filters, views, batch
actions and exports (including recurring exports, which store them on the
`Mensa::Export`). Exports are kept per table, params *and* starting filters
(see below), and so is the state the browser remembers (page, filters, search,
sort, view, grouping, aggregates, folded rows and collapsed groups, whether the
view's filters show behind the eye, the placeholder's row count), so one
record's state isn't replayed on another's, also when a page passes the record
as a starting filter. Column order and hidden columns are kept per table: the
same on every record, so resetting a table on one record clears its column
order and hidden columns on all of them. State saved before this, and that of
records not visited again, stays in the browser's localStorage.

#### Declared params

A param that is the context the table is shown in (the customer whose users it
lists) is best declared with `param`, rather than read in `scope`:

```ruby
class CustomerUsersTable < Mensa::Base
  model User

  param :customer_id, label: ->(id) { Customer.find(id).name }
  param :roles do |roles, params|
    where(role: roles)
  end
  params_required true

  scope { User.all }
end
```

- A declared param narrows the table only when it's present. Without a block
  that's `where(name => value)`; a block runs on the relation, like a filter's
  `scope`, with the value and all of the table's params.
- `label:` turns the value into what people read (the customer's name rather
  than its id); it runs in the table, with the value. Without it the value is
  shown as it is, an array's values separated by commas. It runs once per
  render of the pill.
- `title:` is the param's name in its pill, a string or a proc run in the
  table (`param :screening_profile_id, title: -> { t(".profile") }`). Without
  it that's the model's attribute name, else the param's name humanized.
- A param is present unless it's `nil`, a blank string or an empty array, so
  `false` narrows the table too (the endpoints receive it as `"false"`).
- `params_required true`: when none of the declared params is present, the
  table has no rows (an empty array for a `scope` that isn't a relation).
  Without it the table shows all of its scope.
- The params are applied to the table's `scope` (also one a table defines with
  `def scope`), so everything built on it is narrowed: filters, search, counts,
  trees, previous/next, exports, the verifier, and the endpoints of row actions,
  commands, rows and batch actions, which can't reach records outside the
  context they're given.
- A param narrows, it doesn't authorize: params come from the browser, which
  can send any value (another customer's id). What a user may see belongs in
  `scope` (e.g. `policy_scope(User)`), which every param narrows further;
  `params_required` only keeps a table without its param from showing all of
  its rows.
- Each declared param present shows as a locked pill (a lock, the attribute's
  name and the label) behind the eye button, with the filters of the view. It
  can't be edited or removed, isn't sent as a filter, and stays when the
  filters are cleared. Its icon is `param_pill_locked` in `config.icons`.
- Undeclared params keep working as before: they're in `params`, and `scope`
  can read them.

#### Converting params read in `scope`

Look at each `params[...]` line in a table's `scope`:

- One that's the page's context, which the user shouldn't change, becomes a
  `param`.
- One the user should be able to change or remove becomes a filter on a column.

Say an orders table narrows by a customer or vendor page, by orders from other
pages and by the current location:

```ruby
scope do
  @scope = policy_scope(Order).left_joins(:customer)
  @scope = @scope.where(customer_id: params[:customer_id]) if params[:customer_id].present?
  @scope = @scope.where(vendor_id: params[:vendor_id]) if params[:vendor_id].present?
  @scope = @scope.where(id: params[:order_ids]) if params[:order_ids].present?
  @scope = @scope.where("EXISTS (SELECT 1 FROM order_locations WHERE order_locations.order_id = orders.id AND order_locations.location_id = ?)", Current.location.id)
  @scope
end
```

The page context becomes params, the location a filter that every view
includes, which people see as a pill and can change or remove; `scope` keeps
only the joins:

```ruby
param :customer_id, label: ->(id) { Customer.find(id).name }
param :vendor_id, label: ->(id) { Vendor.find(id).name }
param :order_ids

internal :location do
  filter do
    operators [:is_current, :is]
    scope ->(value, operator) {
      id = (operator == :is_current) ? Current.location.id : value
      where("EXISTS (SELECT 1 FROM order_locations WHERE order_locations.order_id = orders.id AND order_locations.location_id = ?)", id)
    }
  end
end

partial :here do
  filter :location do
    operator :is_current
  end
end

view :default do
  include :here
end

scope { policy_scope(Order).left_joins(:customer) }
```

Custom views saved before the change don't have the new filter, so they'd show
every location; add it to them, e.g. in a data migration.

#### Starting filters

A page can start a table with filters people may remove, with `filters:`, per
column the `value` and, optionally, the `operator`:

```erb
<%= table :orders, filters: {anonymized: {value: true}} %>
<%= table :users, params: {customer_id: @customer.id}, filters: {role: {operator: :is, value: "admin"}} %>
```

- They're the default view's filters, added to the ones it has itself (a
  starting filter wins on the same column): pills behind the eye button,
  which people can change or remove; while they're untouched there's nothing
  to save or reset.
- Removing one is remembered like any change to the filters, and reset
  returns to them.
- Other views don't get them.
- A filter on a column that isn't there or can't be filtered is ignored.
- They travel to Mensa's endpoints inside the table's params, under
  `_filters`, which isn't in `params` inside the table.
- Like params, they're part of the key the browser keeps the table's state
  under, so pages starting it with other filters don't share their state.

### Batch actions

A table with batch actions gets a checkbox per row and a bar with one button
per action. Once every row on the page is checked, the bar offers to select
all rows matching the current search and filters, not only those on the page,
and then to go back to only the page. An action without a form asks to confirm
before it runs on all matching rows, as those are more than the user sees.

`process` gets the selected records, always limited to the table's scope: ids
of records the table doesn't show are ignored.

```ruby
batch :confirm do
  title "Confirm"
  confirm "Confirm the selected users?"
  process do |users|
    users.each(&:confirm!)
  end
end
```

A block that only takes the records gets them as an Array, as before. One that
also takes the `batch` gets a relation, so it can use `find_each` or
`update_all` on thousands of records:

```ruby
process do |users, batch|
  users.update_all(confirmed_at: Time.current)
end
```

The block runs in a view context, so route helpers such as `users_path` work
in it, like in links.

#### Dialogs

Give a batch action a `form` partial and Mensa shows it in a dialog before
running the action:

```ruby
batch :archive do
  title "Archive"
  form "users/archive_form"
  process do |users, batch|
    reason = batch.params[:reason]
    next batch.errors.add(:reason, :blank) if reason.blank?

    users.update_all(archived_reason: reason)
    batch.redirect_to users_path, notice: "#{batch.count} users archived"
  end
end
```

The partial is rendered in Mensa's form with your app's form builder, so you
can use your own inputs:

```erb
<%# app/views/users/_archive_form.html.erb %>
<%= f.label :reason %>
<%= f.text_area :reason %>
```

It gets `f` (scoped to `batch`), `table`, `count` (the number of selected
records) and `batch` as locals. The dialog is added to the page's `<body>`, so
it also works for a table inside a host `<form>`.

What the form submits is in `batch.params`, which only holds the fields under
`batch[...]`. The table's own params are in `batch.table.params`.

Adding to `batch.errors` keeps the dialog open and shows the errors, with the
values that were filled in. Without errors, Mensa redirects back to the table,
or to where the action sends it:

```ruby
batch.redirect_to users_path, notice: "#{batch.count} users archived"
batch.redirect_to notice: "Done" # back to the table, with a notice
```

`batch` also has `user`, `table`, `count` and `records`.

#### Showing batch actions

`show` decides who sees a batch action. It's called with the table, in a view
context. Mensa checks it again when the action is submitted, so it also guards
the endpoint:

```ruby
show { |table| table.current_user.admin? }
```

### Exports

Exporting is built into the table's control bar. Clicking the export button opens
a dialog that lists the user's previous downloads and lets them request a new
export (scope and CSV format). 

#### Export callbacks

Configure callbacks in your Mensa initializer to act on exports, for example to
email the user once their download is ready:

```ruby
Mensa.setup do |config|
  config.callbacks = {
    export_started: ->(export) {},
    export_completed: ->(export) { ExportMailer.with(export: export).ready.deliver_later }
  }
end
```

`export_completed` was called `export_complete` before 0.6.12; that name still
works. Unknown callback names are logged as a warning.

#### Repeating exports

The user can choose to export a table on a regular basis (daily, weekly, monthly, quarterly, bi-yearly, yearly).

When the user selects a repeating export, the table will be exported automatically on the specified schedule.

For this to work you need to have a cron job which runs daily.
When using `sidekiq-cron` or `goodjob` the `RecurringExportsJob` needs to be scheduled to run daily.

If you're just using cron, you can add the following to your crontab:
```
0 0 * * * rails runner "Mensa::RecurringExportsJob.perform_later"
```

### Verifying tables

`Mensa::Verifier` checks that everything a table configures works against your
real database, using the same code paths as requests do:

- **Loads**: the table builds, its SQL builds and the first and last pages load. A
  default `order` or `column_order` naming an unknown column fails. Records are
  sampled for the checks below: some from the first and the last page, and one with
  an empty value for each column, which often breaks render blocks.
- **Columns**: every column (internal ones too) can be selected and, when sortable,
  sorted both ways. Its html and csv renders run for the sampled records, and a
  failure names the record. Columns hidden by a `visible` lambda are reported as
  skipped.
- **Filters**: every filterable column is applied with each of its operators, using
  the first values of its `collection` or a value that fits the column's type, and
  with input the column's type can't hold (e.g. "not a number"). The filter pill's
  text is built. `is_current` is skipped when `Current` has no value for the column.
- **Search**: basic and fuzzy search (on PostgreSQL with `pg_trgm` enabled) for a word taken
  from the records.
- **Rendering**: the `table` helper as your views call it, the rows and filter pills
  as Mensa's controller renders them, the row link and every row action.
- **Exports**: `Mensa::ExportJob` generates the first page of the export, also for
  each view and as a password protected zip. It needs the expected headers
  (skipped for `exportable false`).
- **Column order and visibility**: the columns shown, rendered and exported in a
  reversed order, with an order that lists only one column (like browser state or a
  view saved before the other columns were added, which must still show them all),
  with each column hidden and with all of them hidden.
- **Combined**: search, a filter on every column, sorting on every column and
  grouping with aggregates, all at once.
- **Grouping**: every groupable column and every aggregate, rendered with their
  group headers. A `group_by` or `aggregates` naming a column that doesn't allow
  it fails, because Mensa would silently ignore it.
- **Views**: system views load, render and only refer to existing columns. With
  custom views enabled, saved views load too, and a custom view is created like a
  user saving the table's state would (search, filters, sorting, column order, a
  hidden column and grouping), then validated, replayed and exported. It's never
  saved, and needs a user to own it (`user:`).

It also warns, without failing:

- **N+1 queries**: a query that a render block, the row link or a row action runs for
  each record. The warning shows the query and how to avoid it for the association
  it loads, e.g. preload it with `includes` (and `internal :customer_id`, since Mensa
  only selects the table's columns), select the value in SQL with `attribute`, or
  count in SQL. When none is found, the report confirms it under Rendering, e.g.
  `✓ N+1 queries: none in 18 renders of 7 sampled records`. It needs at least two
  records to tell.
- **Untyped attributes**: an `attribute` without `type` whose SQL isn't text, e.g. a
  boolean `EXISTS (...)`. The warning names the `type` to add.
- **Slow queries**: queries that take `config.verifier_slow_query` seconds (1.0 by
  default) or more.

Pass `strict: true` (or `STRICT=1` to rake) to make warnings fail.

Each check runs on its own, so one failure doesn't hide the others. Everything runs
in a read-only transaction that is rolled back, with small limits, so it is safe to
run against staging. It never writes.

#### From rake

```sh
bin/rails "mensa:verify[inventories]"   # or InventoriesTable
bin/rails mensa:verify_all              # every table in app/tables
```

The tasks print a report of the failures (✗, with the error and SQL) and warnings (!)
and exit non-zero when a check failed. Add `-v`/`--verbose` (or `VERBOSE=1`) to list
every check (✓ passed, - skipped):

```sh
bin/rails "mensa:verify[inventories]" -v
```

Classes and modules that don't descend from `Mensa::Base` (e.g. helpers in
`app/tables`) are skipped, and only reported as such with `-v`.

#### From tests

```ruby
# test/test_helper.rb or spec/rails_helper.rb
require "mensa/testing"

# Minitest
assert_mensa_table_valid InventoriesTable, user: users(:admin)

# RSpec
expect(InventoriesTable).to be_a_valid_mensa_table(user: admin)

# Plain Ruby
result = Mensa::Verifier.new(InventoriesTable, user: admin).call
result.success?  # => true
result.failures  # => [#<struct Mensa::Verifier::Check section: :filters, subject: :status, ...>]
puts result      # the report, also the failure message of the helpers
```

#### Context

Tables often depend on the request: `Current.user`, policy scopes, or the table's
params. Give the verifier that context:

- `user:` and `account:` set `Current.user` and `Current.account` while verifying.
- `context: {organization: org}` sets any other `Current` attributes.
- `params: {customer_id: 1}` sets the table's params (see "Table params").
- A block is called with the verifier before the checks, for any other setup.
- `label: "admin"` names the context in the report.

Html render blocks run in a view context of your `ApplicationController` (see
`config.base_controller`), so url helpers and your helpers work.

From rake, set `USER_ID=` (finds a `User`), `ACCOUNT_ID=` (finds an `Account`) and
`PARAMS='{"customer_id":1}'` (JSON), or configure defaults for every table in
your initializer. The options you pass yourself override these defaults. Return an array of them to
verify every table once for each, e.g. as different kinds of users:

```ruby
Mensa.setup do |config|
  config.verifier_context = ->(table_class) {
    params = {customer_id: Customer.first.id} if table_class == CustomerUsersTable
    [
      {label: "admin", user: User.find_by!(email: "admin@example.com"), params: params},
      {label: "customer", user: User.find_by!(email: "customer@example.com"), params: params}
    ]
  }
end
```

## Contributing

Contribution directions go here.

## License
The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
