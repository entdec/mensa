require "test_helper"

class TreeTest < ActiveSupport::TestCase
  def table(config = {})
    t = AccountsTable.new(config)
    t.name = :accounts
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    t
  end

  def outline(t = table) = t.rows.map { |row| "#{"  " * row.depth}#{row.record.name}" }

  test "rows come depth first, each after its parent, siblings by position" do
    assert_equal ["Assets", "  Cash", "  Bank", "    Current account", "    Savings account", "Liabilities", "  Loans", "Equity"], outline
  end

  test "a row knows its depth and whether it has children" do
    rows = table.rows.index_by { it.record.name }
    assert_equal 2, rows["Savings account"].depth
    assert rows["Bank"].children?
    assert_not rows["Cash"].children?
    assert_not rows["Cash"].context?
  end

  test "siblings follow their positions, also when made in another order" do
    accounts(:cash).update!(position: 5)
    assert_equal ["Assets", "  Bank", "    Current account", "    Savings account", "  Cash", "Liabilities", "  Loans", "Equity"], outline
  end

  test "a filter shows the matches and their ancestors, these for context" do
    t = table(query: "Savings")
    assert_equal ["Assets", "  Bank", "    Savings account"], outline(t)
    rows = t.rows.index_by { it.record.name }
    assert rows["Assets"].context?
    assert rows["Bank"].context?
    assert_not rows["Savings account"].context?
  end

  test "a column filter shows the matches' ancestors too" do
    t = table(filters: {kind: {operator: "is", value: "liabilities"}})
    assert_equal ["Liabilities", "  Loans"], outline(t)
  end

  test "sorting and grouping don't apply to a tree" do
    t = table(order: {name: "desc"})
    assert_equal "Assets", t.rows.first.record.name
    assert_not t.column(:name).sortable?
  end

  test "pages are whole top-level subtrees" do
    t = table(tree_page_size: 6)
    assert_equal 2, t.pagy_details.last
    assert_equal ["Assets", "  Cash", "  Bank", "    Current account", "    Savings account"], outline(t)
    assert_equal [1, 5, 8], [t.pagy_details.from, t.pagy_details.to, t.pagy_details.count]

    t = table(tree_page_size: 6, page: 2)
    assert_equal ["Liabilities", "  Loans", "Equity"], outline(t)
    assert_equal [6, 8], [t.pagy_details.from, t.pagy_details.to]
  end

  test "a subtree larger than a page is a page of its own" do
    t = table(tree_page_size: 2)
    assert_equal 3, t.pagy_details.last
    assert_equal 5, t.rows.size
  end

  test "a row of the scope whose parent isn't in it is at the top" do
    t = table(scope: -> { Account.where.not(code: "1") })
    assert_equal ["Cash", "Bank", "  Current account", "  Savings account", "Liabilities", "  Loans", "Equity"], outline(t)
  end

  test "the first column's cells are indented, with a toggle when they have children" do
    t = table
    t.original_view_context = ApplicationController.new.view_context
    row = t.rows.find { it.record.name == "Bank" }
    html = Mensa::Cell.new(row: row, column: t.display_columns.first).render(:html)
    assert_includes html, "--mensa-tree-depth: 1"
    assert_includes html, "mensa-tree__toggle"
    assert_includes html, %(data-mensa-editable="true")
  end

  test "a scope's joins keep their names, for the columns that use them" do
    t = AccountParentsTable.new
    t.name = :account_parents
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    rows = t.rows.to_h { [it.record.name, it.record[:parent_name]] }
    assert_equal "Bank", rows["Savings account"]
    assert_nil rows["Assets"]
  end

  test "whether an account may be deleted or its balance edited is known without a query per row" do
    t = table
    rows = t.rows
    balance = t.column(:balance)
    delete = t.commands.find { it.name == :delete }
    queries = 0
    counting = ->(*, payload) { queries += 1 unless payload[:name] == "SCHEMA" || payload[:cached] }

    leaves = ActiveSupport::Notifications.subscribed(counting, "sql.active_record") do
      rows.select { balance.editable_for?(it.record) && delete.show?(it.record) }.map { it.record.name }
    end
    assert_equal 0, queries
    assert_equal ["Cash", "Current account", "Savings account", "Loans", "Equity"], leaves
  end

  test "a filter that hides an account's sub-accounts doesn't make it deletable" do
    t = table(query: "Bank")
    bank = t.rows.find { it.record.name == "Bank" }
    assert_not bank.children?
    assert_not t.commands.find { it.name == :delete }.show?(bank.record)
  end

  test "an account Mensa finds by itself, for a command, is asked whether it has sub-accounts" do
    assert_not AccountsTable.leaf?(Account.find(accounts(:bank).id))
    assert AccountsTable.leaf?(Account.find(accounts(:cash).id))
  end
end
