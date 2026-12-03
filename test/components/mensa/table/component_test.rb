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
end
