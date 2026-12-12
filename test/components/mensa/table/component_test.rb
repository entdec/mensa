# frozen_string_literal: true

require "test_helper"

class TableComponentTest < ViewComponent::TestCase
  test "the rows' frame is the table's own child, as apps style it" do
    render_inline(Mensa::Table::Component.new(:accounts, original_view_context: vc_test_controller.view_context))

    assert_selector ".mensa-table > turbo-frame.mensa-table__rows"
    assert_no_selector ".mensa-table__body"
  end

  test "with a pane, the rows' frame and the pane are side by side in a body" do
    render_inline(Mensa::Table::Component.new(:accounts, pane: true, original_view_context: vc_test_controller.view_context))

    assert_selector ".mensa-table > .mensa-table__body > turbo-frame.mensa-table__rows"
    assert_selector ".mensa-table__body > .mensa-table__pane"
  end

  test "until its rows arrive the frame holds the columns' names over rows of bars" do
    render_inline(Mensa::Table::Component.new(:users, original_view_context: vc_test_controller.view_context))

    placeholder = "turbo-frame.mensa-table__rows > .mensa-table__placeholder[aria-hidden='true'][inert]"
    assert_selector placeholder
    assert_selector "#{placeholder} .mensa-table__placeholder-header .mensa-table__placeholder-cell", text: "First name"
    assert_selector "#{placeholder} .mensa-table__placeholder-rows .mensa-table__placeholder-row", count: Mensa::Placeholder::Component::ROWS

    # A cell for each column shown, and a narrow one for the checkbox and for the actions
    table = Mensa.for_name(:users)
    cells = table.display_columns.size + 2
    assert_selector "#{placeholder} .mensa-table__placeholder-header .mensa-table__placeholder-cell", count: cells
    assert_selector "#{placeholder} .mensa-table__placeholder-row:first-child .mensa-table__placeholder-bar", count: table.display_columns.size
  end

  test "the placeholder isn't a table, so nothing that waits for a table's rows finds it" do
    render_inline(Mensa::Table::Component.new(:users, original_view_context: vc_test_controller.view_context))

    assert_no_selector "turbo-frame table, turbo-frame tbody, turbo-frame tr, turbo-frame th, turbo-frame td"
  end

  test "a table without a header has a placeholder without one" do
    render_inline(Mensa::Table::Component.new(:headerless_users, original_view_context: vc_test_controller.view_context))

    assert_selector ".mensa-table__placeholder-rows .mensa-table__placeholder-row", count: Mensa::Placeholder::Component::ROWS
    assert_no_selector ".mensa-table__placeholder-header"
  end

  test "config.placeholder = false leaves the frame empty" do
    Mensa.config.placeholder = false
    render_inline(Mensa::Table::Component.new(:users, original_view_context: vc_test_controller.view_context))

    assert_selector "turbo-frame.mensa-table__rows"
    assert_no_selector ".mensa-table__placeholder"
  ensure
    Mensa.config.placeholder = true
  end
end
