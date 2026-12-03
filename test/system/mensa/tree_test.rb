require "application_system_test_case"

class TreeSystemTest < ApplicationSystemTestCase
  setup do
    visit accounts_url
    clear_local_storage
  end

  def row(name) = find("tbody tr", text: name, match: :first)

  def names = all("tbody tr:not(.hidden) td[data-mensa-column='name']").map(&:text)

  def cell(name, column) = row(name).find("td[data-mensa-column='#{column}']")

  test "a tree's rows are indented and fold away under their parent, remembered" do
    visit accounts_url
    assert_equal ["Assets", "Cash", "Bank", "Current account", "Savings account", "Liabilities", "Loans", "Equity"], names

    row("Bank").find(".mensa-tree__toggle").click
    assert_no_selector "tbody tr:not(.hidden)", text: "Savings account"
    assert_equal ["Assets", "Cash", "Bank", "Liabilities", "Loans", "Equity"], names

    visit accounts_url
    assert_selector "tbody tr", text: "Equity"
    assert_equal ["Assets", "Cash", "Bank", "Liabilities", "Loans", "Equity"], names
  end

  test "a cell is edited in place and saved with Enter" do
    visit accounts_url
    cell("Cash", "name").double_click
    find("input.mensa-table__editor").fill_in(with: "Petty cash")
    find("input.mensa-table__editor").send_keys(:enter)

    assert_selector "tbody td[data-mensa-column='name']", text: "Petty cash"
    assert_equal "Petty cash", accounts(:cash).reload.name
    assert_selector "td.mensa-table__cell--selected", text: "Petty cash"
  end

  test "editing a cell keeps its row's height and its column's width" do
    visit accounts_url
    size = ->(td) { evaluate_script("[arguments[0].closest('tr').offsetHeight, arguments[0].offsetWidth]", td) }
    td = cell("Savings account", "name")
    before = size.call(td)

    td.double_click
    assert_selector "input.mensa-table__editor"
    assert_equal before, size.call(find("td.mensa-table__cell--editing"))
  end

  test "what doesn't save is shown at the cell" do
    visit accounts_url
    cell("Cash", "name").double_click
    find("input.mensa-table__editor").fill_in(with: "")
    find("input.mensa-table__editor").send_keys(:enter)

    assert_selector "td.mensa-table__cell--error"
    assert_equal "Cash", accounts(:cash).reload.name
  end

  test "keys move the selected cell and run the table's commands" do
    visit accounts_url
    cell("Bank", "code").click
    assert_selector "td.mensa-table__cell--selected", text: "110"

    find("td.mensa-table__cell--selected").send_keys(:tab)
    assert_selector "tbody tr[data-mensa-depth='2']", text: "Bank"
    assert_equal accounts(:cash), accounts(:bank).reload.parent
    assert_selector "td.mensa-table__cell--selected", text: "110"

    find("td.mensa-table__cell--selected").send_keys([:shift, :tab])
    assert_selector "tbody tr[data-mensa-depth='1']", text: "Bank"

    find("td.mensa-table__cell--selected").send_keys(:down)
    assert_selector "td.mensa-table__cell--selected", text: "1101"
  end

  test "a command's new row is selected and edited" do
    visit accounts_url
    cell("Cash", "name").click
    find("td.mensa-table__cell--selected").send_keys([:control, :enter])

    assert_selector "td.mensa-table__cell--editing input.mensa-table__editor"
    find("input.mensa-table__editor").fill_in(with: "Petty cash")
    find("input.mensa-table__editor").send_keys(:enter)
    assert_no_selector "input.mensa-table__editor"
    assert_selector "td.mensa-table__cell--selected", text: "Petty cash"
    assert_equal ["Assets", "Cash", "Petty cash", "Bank", "Current account", "Savings account", "Liabilities", "Loans", "Equity"], names
  end

  test "the pane hears where the rows are" do
    visit accounts_url
    assert_selector ".mensa-table__pane div", count: 8
    row("Bank").find(".mensa-tree__toggle").click
    assert_selector ".mensa-table__pane div", count: 6
  end
end
