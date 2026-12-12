require "test_helper"
require "pry"

class FormatColumnTable < Mensa::Base
  model User

  column(:created_at)

  column(:updated_at) do
    format :iso8601 do
      time_zone { Time.zone }
    end
  end
end

class RelativeColumnTable < Mensa::Base
  model User

  column(:created_at) { format :relative }
  column(:updated_at) do
    format :relative do
      within { 2.days }
    end
  end
end

class RenderOnlyColumnTable < Mensa::Base
  model User

  column(:first_name)
  column(:customer) do
    render do
      html { |user| user.customer_id }
    end
  end
  column(:full_name) do
    method :to_s
    filter do
      scope ->(value) { where("users.first_name ILIKE ?", value) }
    end
  end
  column(:hidden_first_name) do
    attribute "users.first_name"
    sortable false
    filter false
  end
  column(:users_count) do
    sortable true
  end
  internal :customer_id

  scope -> { User.select("users.*, 1 AS users_count") }
end

# The customer column shadows the User#customer association
class ShadowingAttributeColumnTable < Mensa::Base
  model User

  column(:customer) do
    attribute "upper(users.first_name)"
  end
end

# The customer column comes from an alias in the scope, not User#customer
class ShadowingAliasColumnTable < Mensa::Base
  model User

  column(:customer)

  scope -> { User.select("users.*, 'aliased' AS customer") }
end

# The customer column calls User#customer, as it asks for it
class MethodColumnTable < Mensa::Base
  model User

  column(:customer) do
    method true
  end
  internal :customer_id
end

class ColumnTest < ActiveSupport::TestCase
  test "it returns the quoted attribute" do
    t = TestTable.new({})
    subject = t.column(:first_name)
    assert_equal "users.first_name", subject.attribute
  end
  test "it return the specified attribute" do
    t = TestTable.new({})
    subject = t.column(:name)
    assert_equal "CONCAT(first_name, last_name) AS name", subject.attribute
  end
  test "it return the specified attribute_for_condition" do
    t = TestTable.new({})
    subject = t.column(:name)
    assert_equal "CONCAT(first_name, last_name)", subject.attribute_for_condition
  end

  test "format defaults to db config hash" do
    t = FormatColumnTable.new({})
    subject = t.column(:created_at)

    assert_equal({format: :long}, subject.config[:format])
    assert_equal :long, subject.format.format
    assert_equal Time.zone, subject.format.time_zone
  end

  test "format stores name attribute and nested options in a single hash" do
    t = FormatColumnTable.new({})
    subject = t.column(:updated_at)
    format_config = subject.config[:format]

    assert_equal :iso8601, format_config[:format]
    assert_kind_of Proc, format_config[:time_zone]
    assert_equal({format: :iso8601, time_zone: format_config[:time_zone]}, format_config)
    assert_equal :iso8601, subject.format.format
    assert_equal Time.zone, subject.format.time_zone
  end

  test "a cell renders html inside its td and csv without one" do
    t = TestTable.new({})
    user = users(:asml_user)
    cell = Mensa::Cell.new(row: Mensa::Row.new(t, user), column: t.column(:first_name))

    assert_equal "<td>#{user.first_name}</td>", cell.render(:html)
    assert_predicate cell.render(:html), :html_safe?
    assert_equal user.first_name, cell.render(:csv)
  end

  test "a cell's text is what the sanitizer makes of it, also when it isn't asked" do
    t = TestTable.new({})
    html = ->(value) { Mensa::Cell.new(row: nil, column: t.column(:first_name), value: value).formatted(:html) }
    sanitizer = Class.new { include ActionView::Helpers::SanitizeHelper }.new

    plain = ["Peter", "", " padded ", "Müller – ☃ 😀", %(quotes " and '), "tab\there", "line\nbreak"]
    markup = ["1 < 2", "a > b", "R&D", "<b>bold</b>", "<script>alert(1)</script>x", "x\r\ny", "a\u00a0b", "nul\0"]
    (plain + markup).each do |text|
      assert_equal sanitizer.sanitize(text), html.call(text), text.inspect
      assert_predicate html.call(text), :html_safe?
    end
    plain.each { assert_no_match Mensa::Cell::MARKUP, it }
    markup.each { assert_match Mensa::Cell::MARKUP, it }

    invalid = "caf\xE9".dup.force_encoding("UTF-8")
    assert_equal sanitizer.sanitize(invalid), html.call(invalid)
  end

  test "a boolean cell's icons are the configured ones" do
    t = TestTable.new({})
    row = Mensa::Row.new(t, users(:asml_user))
    cell = ->(value) { Mensa::Cell.new(row: row, column: t.column(:first_name)).tap { |c| c.define_singleton_method(:value) { value } } }
    icons = Mensa.config.icons
    Mensa.config.icons = icons.merge(cell_true: "fa-light fa-check", cell_false: "fa-light fa-xmark")

    assert_equal %(<td><i class="fa-light fa-check"></i></td>), cell.call(true).render(:html)
    assert_equal %(<td><i class="fa-light fa-xmark"></i></td>), cell.call(false).render(:html)
  ensure
    Mensa.config.icons = icons
  end

  test "a cell escapes unsafe output of a custom html render inside its td" do
    t = TestTable.new({})
    t.original_view_context = ApplicationController.new.view_context
    column = Mensa::Column.new(:first_name, config: {render: {html: ->(user) { "<b>#{user.first_name}</b>" }}}, table: t)
    cell = Mensa::Cell.new(row: Mensa::Row.new(t, users(:asml_user)), column: column)

    assert_equal "<td>&lt;b&gt;#{users(:asml_user).first_name}&lt;/b&gt;</td>", cell.render(:html)
  end

  test "a cell uses the td a custom html render returns" do
    t = TestTable.new({})
    t.original_view_context = ApplicationController.new.view_context
    column = Mensa::Column.new(:first_name, config: {render: {html: ->(user) { content_tag(:td, user.first_name, class: "highlight") }}}, table: t)
    cell = Mensa::Cell.new(row: Mensa::Row.new(t, users(:asml_user)), column: column)

    assert_equal %(<td class="highlight">#{users(:asml_user).first_name}</td>), cell.render(:html)
  end

  test "a cell wraps other html from a custom html render in a td" do
    t = TestTable.new({})
    t.original_view_context = ApplicationController.new.view_context
    column = Mensa::Column.new(:first_name, config: {render: {html: ->(user) { content_tag(:span, user.first_name, class: "badge") }}}, table: t)
    cell = Mensa::Cell.new(row: Mensa::Row.new(t, users(:asml_user)), column: column)

    assert_equal %(<td><span class="badge">#{users(:asml_user).first_name}</span></td>), cell.render(:html)
  end

  test "a plain string starting with a td is escaped, not used as the td" do
    t = TestTable.new({})
    t.original_view_context = ApplicationController.new.view_context
    column = Mensa::Column.new(:first_name, config: {render: {html: ->(user) { "<td>x</td>" }}}, table: t)
    cell = Mensa::Cell.new(row: Mensa::Row.new(t, users(:asml_user)), column: column)

    assert_equal "<td>&lt;td&gt;x&lt;/td&gt;</td>", cell.render(:html)
  end

  def render_only_table(config = {})
    t = RenderOnlyColumnTable.new(config)
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    t
  end

  test "columns with SQL are sortable and filterable by default" do
    column = render_only_table.column(:first_name)

    assert column.sql?
    assert column.sortable?
    assert column.filter?
  end

  test "render only columns are not sortable or filterable by default" do
    column = render_only_table.column(:customer)

    assert_not column.sql?
    assert_not column.sortable?
    assert_not column.filter?
    assert_nil column.filter
  end

  test "a column without SQL is filterable with a filter scope of its own" do
    column = render_only_table.column(:full_name)

    assert_not column.sortable?
    assert column.filter?
  end

  test "sortable false and filter false still turn them off for columns with SQL" do
    column = render_only_table.column(:hidden_first_name)

    assert_not column.sortable?
    assert_not column.filter?
  end

  test "sort and filter requests on render only columns are ignored" do
    t = render_only_table(order: {customer: :asc}, filters: {customer: {value: "x"}})

    assert_empty t.active_filters
    assert_no_match(/customer asc/i, t.ordered_scope.to_sql)
    assert_equal User.count, t.ordered_scope.to_a.size
  end

  test "an explicitly sortable column without an attribute sorts on its name, e.g. an alias in the scope" do
    t = render_only_table(order: {users_count: :desc})

    assert t.column(:users_count).sortable?
    assert_match(/ORDER BY users_count desc/, t.ordered_scope.to_sql)
    assert_equal User.count, t.ordered_scope.to_a.size
  end

  test "columns a column_order doesn't list are kept and come after the listed ones" do
    # e.g. browser state or a view saved before :email and :role were added
    t = UsersTable.new(column_order: %w[last_name first_name], filters: {role: {value: "admin"}})
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))

    assert_equal %i[last_name first_name email role customer_name created_at updated_at], t.display_columns.map(&:name)
    assert_equal [:role], t.active_filters.map { |filter| filter.column.name }
    assert_match(/"users"."email"/, UsersTable.new(column_order: %w[last_name first_name]).selected_scope.to_sql)
    assert t.rows.all? { |row| row.record.role == "admin" }
  end

  test "a column with an attribute shows the selected value, not a model method of the same name" do
    t = ShadowingAttributeColumnTable.new({})
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    user = users(:asml_user)
    row = t.rows.find { |r| r.record.id == user.id }

    assert_equal user.first_name.upcase, row.value(t.column(:customer))
  end

  test "an alias in the scope is shown, not a model method of the same name" do
    t = ShadowingAliasColumnTable.new({})
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))

    assert_equal ["aliased"], t.rows.map { |row| row.value(t.column(:customer)) }.uniq
  end

  test "method true calls the model method named after the column" do
    t = MethodColumnTable.new({})
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    row = t.rows.find { |r| r.record.id == users(:asml_user).id }

    assert_equal users(:asml_user).customer, row.value(t.column(:customer))
  end

  test "a column hidden by default shows once the column customizer turns it on" do
    table = UsersWithHiddenColumnTable.new
    assert_not table.column(:email).visible?

    table = UsersWithHiddenColumnTable.new(column_order: %w[first_name last_name email])
    assert table.column(:email).visible?

    table = UsersWithHiddenColumnTable.new(column_order: %w[first_name last_name email], hidden_columns: %w[last_name email])
    assert_not table.column(:email).visible?
    assert_not table.column(:last_name).visible?
    assert table.column(:first_name).visible?
  end

  test "hidden columns without the customizer's order only hide" do
    table = UsersWithHiddenColumnTable.new(hidden_columns: %w[last_name])
    assert_not table.column(:last_name).visible?
    assert_not table.column(:email).visible?
  end

  test "a relative format shows how long ago within its range, the time itself in its title, and its date further off" do
    travel_to Time.zone.local(2026, 12, 6, 12, 0) do
      t = RelativeColumnTable.new({})
      row = Mensa::Row.new(t, users(:asml_user))
      cell = ->(name, value) { Mensa::Cell.new(row: row, column: t.column(name)).tap { |c| c.define_singleton_method(:value) { value } } }

      I18n.with_locale(:en) do
        html = cell.call(:created_at, 3.hours.ago).render(:html)
        assert_includes html, ">about 3 hours ago</time>"
        assert_includes html, %(datetime="#{3.hours.ago.iso8601}")
        assert_includes html, %(title="#{I18n.l(3.hours.ago, format: :long)}")
        assert_includes cell.call(:created_at, 2.days.from_now).render(:html), ">in 2 days</time>"
        assert_includes cell.call(:created_at, Time.zone.local(2026, 11, 15, 9, 0)).render(:html), ">15 Nov</time>"
        assert_includes cell.call(:created_at, Time.zone.local(2025, 10, 6, 9, 0)).render(:html), ">6 Oct 2025</time>"
        assert_includes cell.call(:updated_at, 3.days.ago).render(:html), ">3 Dec</time>"

        assert_includes cell.call(:created_at, Date.current).render(:html), ">Today</time>"
        assert_includes cell.call(:created_at, Date.yesterday).render(:html), ">Yesterday</time>"
        assert_includes cell.call(:created_at, 3.days.ago.to_date).render(:html), ">3 days ago</time>"
      end
    end
  end

  test "a relative format's CSV is the time itself" do
    t = RelativeColumnTable.new({})
    time = Time.zone.local(2026, 11, 15, 9, 0)
    cell = Mensa::Cell.new(row: Mensa::Row.new(t, users(:asml_user)), column: t.column(:created_at))
    cell.define_singleton_method(:value) { time }

    assert_equal time.to_fs(:long), cell.render(:csv)
  end

  test "a column without a format takes its name's from the configured column formats" do
    formats = Mensa.config.column_formats
    Mensa.config.column_formats = {updated_at: :relative}
    table = Class.new(Mensa::Base) do
      model User
      column(:updated_at)
      column(:created_at)
    end
    own = Class.new(Mensa::Base) do
      model User
      column(:updated_at) { format :short }
    end

    assert_predicate table.new({}).column(:updated_at).format, :relative?
    assert_equal :long, table.new({}).column(:created_at).format.format
    assert_equal :short, own.new({}).column(:updated_at).format.format
  ensure
    Mensa.config.column_formats = formats
  end
end
