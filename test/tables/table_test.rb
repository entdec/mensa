require "test_helper"
require "pry"

class InitializeExplodingScopeTable < Mensa::Base
  model User

  column(:first_name)

  scope do
    raise "scope should not run during initialize"
  end
end

# A read-only model backed by a subquery, without an id column.
class RoleCount < ApplicationRecord
  self.table_name = "role_counts"

  def self.load_schema!
    @columns_hash = {}
  end

  def self.column_names
    %w[role total]
  end

  def self.subquery
    from(User.group(:role).select("role, COUNT(*) AS total"), :role_counts)
  end
end

class RoleCountsTable < Mensa::Base
  model RoleCount

  column(:role)
  column(:total)

  scope { RoleCount.subquery }
end

class UnnamedDefaultViewTable < Mensa::Base
  model User

  column(:first_name)
  column(:role)

  view :default do
    filter :role do
      value "user"
    end
  end
end

class PartialViewsTable < Mensa::Base
  model User

  column(:first_name)
  column(:role)
  column(:email)

  ADMINS = proc do
    filter :role do
      value "admin"
    end
  end

  partial :users do
    filter :role do
      value "user"
    end
    hidden_columns [:email]
  end

  view :default do
    include :users
  end

  view :admins do
    include :users
    include ADMINS
  end
end

class TableTest < ActiveSupport::TestCase
  test "views include partials and blocks, later definitions override them" do
    views = PartialViewsTable.new({}).system_views.index_by(&:id)

    assert_equal "user", views[:default].config.dig(:filters, :role, :value)
    assert_equal [:email], views[:default].config[:hidden_columns]
    assert_equal "admin", views[:admins].config.dig(:filters, :role, :value)
    assert_equal [:email], views[:admins].config[:hidden_columns]
  end

  test "including an unknown partial raises" do
    error = assert_raises(ArgumentError) do
      Class.new(Mensa::Base) do
        model User
        view(:default) { include :missing }
      end
    end
    assert_match(/Unknown view partial :missing/, error.message)
  end

  test "it returns the right column" do
    t = TestTable.new({})
    subject = t.column(:first_name)
    assert_equal :first_name, subject.name

    subject = t.column(:last_name)
    assert_equal :last_name, subject.name
  end

  test "it returns the sort_direction for nil" do
    t = TestTable.new({})
    subject = t.column(:first_name)
    assert_nil subject.sort_direction
  end

  test "it returns the sort_direction for asc" do
    t = TestTable.new({order: {first_name: :asc}})
    subject = t.column(:first_name)
    assert_equal :asc, subject.sort_direction
  end

  test "it returns the sort_direction for desc" do
    t = TestTable.new({order: {first_name: :desc}})
    subject = t.column(:first_name)
    assert_equal :desc, subject.sort_direction
  end

  test "it returns the right direction after consecutive calls" do
    t = TestTable.new({})
    result = t.send(:order_hash, {first_name: :asc})
    assert_equal({first_name: :asc}, result)

    t = TestTable.new(result)
    result = t.send(:order_hash, {first_name: :desc})
    assert_equal({first_name: :desc}, result)

    t = TestTable.new(result)
    result = t.send(:order_hash, {first_name: nil})
    assert_equal({first_name: ""}, result)
  end

  test "it sets order correctly" do
    t = TestTable.new(ActionController::Parameters.new(order: {first_name: :asc}).permit!.to_h.deep_symbolize_keys)
    result = t.send(:order_hash, {last_name: :asc})
    assert_equal({first_name: :asc, last_name: :asc}, result)
  end

  test "it returns row link" do
    t = TestTable.new({})
    result = t.link
    assert_equal Proc, result.class
    assert_equal 1, result.arity
  end

  test "a row's link carries the table's state only to a page that steps through its records (Mensa::TableNavigation)" do
    assert Mensa.table_navigation?("/customers/1/edit")
    assert Mensa.table_navigation?("http://example.com/users/1?x=1")
    assert_not Mensa.table_navigation?("/plain_pages/1"), "its controller doesn't include it"
    assert_not Mensa.table_navigation?("/nowhere/at/all")
    assert_not Mensa.table_navigation?("")

    table = Mensa.for_name(:customers, order: {name: :desc})
    assert table.navigation_for?("/customers/1/edit")
    assert table.navigation_for?("/plain_pages/1"), "decided once, by the first row's link"
    plain = Mensa.for_name(:customers, order: {name: :desc})
    assert_not plain.navigation_for?("/plain_pages/1")
    assert_equal "/plain_pages/1", Mensa::Row.new(plain, Customer.new(id: 1)).send(:append_navigation_context, "/plain_pages/1")
  end

  test "a row's link gets the table's state as its query, merged into one it has" do
    table = Mensa.for_name(:customers, order: {name: :desc}, filters: {country: {value: "NL"}}, query: "a b")
    table.original_view_context = Mensa.offline_view_context
    row = ->(link) {
      table.config[:link] = ->(customer) { link }
      Mensa::Row.new(table, customers(:asml))
    }
    state = table.navigation_context.deep_stringify_keys

    plain = row.call("/customers/1/edit").link
    assert_equal "/customers/1/edit?#{state.to_query}", plain

    with_query = URI.parse(row.call("/customers/1/edit?tab=notes&query=own").link)
    query = Rack::Utils.parse_nested_query(with_query.query)
    assert_equal "notes", query["tab"]
    assert_equal "own", query["query"], "the link's own wins"
    assert_equal "desc", query.dig("order", "name")

    with_fragment = URI.parse(row.call("/customers/1/edit#notes").link)
    assert_equal "notes", with_fragment.fragment
    assert_equal "desc", Rack::Utils.parse_nested_query(with_fragment.query).dig("order", "name")
  end

  test "a row's link is worked out once" do
    table = Mensa.for_name(:customers, {})
    table.original_view_context = Mensa.offline_view_context
    calls = 0
    table.config[:link] = ->(customer) { calls += 1 and "/plain_pages/1" }
    row = Mensa::Row.new(table, customers(:asml))

    2.times { row.link_attributes }
    assert_equal 1, calls
  end

  test "a table's model and scope blocks run once" do
    calls = 0
    table_class = Class.new(Mensa::Base) do
      model User
      scope { calls += 1 and User.all }
      column(:email)
    end
    table = table_class.new({})
    3.times { table.scope }
    assert_equal 1, calls
    assert_equal User, table.model
  end

  test "it automatically adds internal fk columns for joined associations" do
    t = UsersTable.new({})

    assert t.column(:customer_id).internal?
    assert_includes t.display_columns.map(&:name), :customer_name
    assert_not_includes t.display_columns.map(&:name), :customer_id
  end

  test "internal helper disables filtering on the generated column" do
    t = TestTable.new({})
    column = t.column(:customer_id)

    assert_equal true, column.internal?
    assert_equal false, column.filter?
    assert_nil column.filter
  end

  test "next_record and previous_record follow table ordering" do
    t = TestTable.new({order: {email: :asc}})
    ordered_ids = t.ordered_scope.pluck(:id)
    middle_record = User.find(ordered_ids[1])

    assert_equal ordered_ids[2], t.next_record(middle_record)&.id
    assert_equal ordered_ids[0], t.previous_record(middle_record)&.id
  end

  test "next_record and previous_record respect active filters" do
    t = CustomerTable.new({order: {name: :asc}, filters: {country: {value: "NL"}}})
    ordered_ids = t.ordered_scope.pluck(:id)
    middle_record = Customer.find(ordered_ids[1])

    assert_equal ordered_ids[2], t.next_record(middle_record)&.id
    assert_equal ordered_ids[0], t.previous_record(middle_record)&.id

    outside_filtered_scope = customers(:sap)
    assert_nil t.next_record(outside_filtered_scope)
    assert_nil t.previous_record(outside_filtered_scope)
  end

  test "next_record and previous_record ignore pagination" do
    unpaged_table = TestTable.new({order: {email: :asc}})
    paged_table = TestTable.new({order: {email: :asc}, page: 2})
    target_record = User.find(unpaged_table.ordered_scope.pluck(:id)[5])

    assert_equal unpaged_table.next_record(target_record)&.id, paged_table.next_record(target_record)&.id
    assert_equal unpaged_table.previous_record(target_record)&.id, paged_table.previous_record(target_record)&.id
  end

  test "next_record and previous_record return nil at boundaries" do
    t = TestTable.new({order: {email: :asc}})
    ordered_ids = t.ordered_scope.pluck(:id)
    first_record = User.find(ordered_ids.first)
    last_record = User.find(ordered_ids.last)

    assert_nil t.previous_record(first_record)
    assert_nil t.next_record(last_record)
  end

  test "unknown column names in browser state are ignored" do
    t = TestTable.new({
      column_order: %w[gone last_name first_name],
      hidden_columns: %w[gone role],
      order: {gone: :asc, last_name: :desc},
      filters: {gone: {value: "x"}}
    })

    # Columns the order doesn't list (:name) follow the ones it does
    assert_equal %i[last_name first_name name], t.display_columns.map(&:name)
    assert_empty t.active_filters
    assert_nothing_raised { t.ordered_scope.to_a }
    assert_no_match(/gone/, t.ordered_scope.to_sql)
  end

  test "filters are customized only when they differ from the view's" do
    view = DefaultFilteredUsersTable.new.default_system_view
    table = ->(config) { DefaultFilteredUsersTable.new(config).tap { |t| t.table_view = view } }

    refute table.call(filters: {customer_name: {operator: "is", value: "Audi"}}).filters_customized?
    refute table.call(filters: {customer_name: {value: ["Audi"]}}).filters_customized?
    assert table.call(filters: {customer_name: {operator: "is", value: "BMW"}}).filters_customized?
    assert table.call(filters: {}).filters_customized?
    assert table.call(filters: {customer_name: {value: "Audi"}, role: {value: "guest"}}).filters_customized?
  end

  test "a column_order with only unknown names falls back to all columns" do
    t = TestTable.new({column_order: %w[gone]})

    assert_equal %i[first_name last_name name role], t.display_columns.map(&:name)
  end

  test "order on a model attribute that isn't a column is kept" do
    t = TestTable.new({order: {email: :asc}})

    assert_match(/email asc/i, t.ordered_scope.to_sql)
  end

  test "selected_scope only selects id when the relation has that column" do
    assert_match(/"id"|\bid\b/, TestTable.new({}).selected_scope.to_sql)

    t = RoleCountsTable.new({})
    assert_no_match(/\bid\b/, t.selected_scope.to_sql)
    assert_equal User.distinct.count(:role), t.selected_scope.to_a.size
  end

  test "path_with_params carries the table's params and storage_key ignores them" do
    customer = customers(:asml)
    t = Mensa.for_name("customer_users", params: {customer_id: customer.id})

    assert_equal "/x?params%5Bcustomer_id%5D=#{customer.id}", t.path_with_params("/x")
    assert_equal "customer_users", t.storage_key
    assert_equal "/x", TestTable.new({}).path_with_params("/x")
  end

  test "state is kept per params, layout per table" do
    build = lambda do |params|
      t = Mensa.for_name("customer_users", params: params)
      t.original_view_context = ApplicationController.new.view_context
      t
    end
    asml = build.call(customer_id: customers(:asml).id)
    sap = build.call(customer_id: customers(:sap).id)
    without = build.call({})

    assert_equal asml.storage_key, sap.storage_key
    assert_not_equal asml.state_storage_key, sap.state_storage_key
    assert asml.state_storage_key.start_with?("#{asml.storage_key}-")
    assert_equal without.storage_key, without.state_storage_key

    # Starting filters count too: pages starting it on another record's filters
    # don't share their state
    with_filters = build.call(customer_id: customers(:asml).id, _filters: {role: {value: "admin"}})
    other_filters = build.call(customer_id: customers(:asml).id, _filters: {role: {value: "user"}})
    only_filters = build.call(_filters: {role: {value: "admin"}})
    assert_not_equal asml.state_storage_key, with_filters.state_storage_key
    assert_not_equal with_filters.state_storage_key, other_filters.state_storage_key
    assert_not_equal without.state_storage_key, only_filters.state_storage_key
    assert only_filters.state_storage_key.start_with?("#{only_filters.storage_key}-")
  end

  test "a redefined default view without a name keeps the translated name" do
    view = UnnamedDefaultViewTable.new({}).default_system_view

    assert_equal I18n.t("mensa.views.default"), view.name
    assert_equal "user", view.config.dig(:filters, :role, :value)
  end

  test "a redefined default view can set its own name" do
    assert_equal "All users", Mensa.for_name("users").default_system_view.name
  end

  test "ordering on a column with a custom attribute expression" do
    t = TestTable.new({order: {name: :desc}})
    expected = User.order(Arel.sql("CONCAT(first_name, last_name) DESC")).pluck(:id)

    assert_nothing_raised { t.ordered_scope.to_a }
    assert_equal expected, t.ordered_scope.pluck(:id)
  end

  test "order direction is case insensitive" do
    t = TestTable.new({order: {first_name: "DESC"}})

    assert_match(/"first_name" desc NULLS LAST/, t.ordered_scope.to_sql[/ORDER BY.*/])
  end

  test "unknown order directions are ignored" do
    t = TestTable.new({order: {first_name: "asc; DROP TABLE users", last_name: :asc}})
    sql = t.ordered_scope.to_sql

    assert_no_match(/DROP/, sql)
    assert_equal 'ORDER BY "users"."last_name" asc NULLS LAST', sql[/ORDER BY.*/]
  end
end
