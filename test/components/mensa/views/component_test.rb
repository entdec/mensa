# frozen_string_literal: true

require "test_helper"

class ViewsComponentTest < ViewComponent::TestCase
  test "a saved view of the user's own has its menu; one without an owner, which nobody can rename or delete, has none" do
    # The test app's Current.user is always the first user
    own = Mensa::TableView.create!(table_name: "users", name: "Mine", user: User.first, config: {})
    shared = Mensa::TableView.create!(table_name: "users", name: "Everyone's", user: nil, config: {})
    table = Mensa.for_name(:users)
    table.original_view_context = vc_test_controller.view_context

    render_inline(Mensa::Views::Component.new(table: table))

    assert_selector "li[data-view-id='#{own.id}'] .mensa-table__views__option-menu"
    assert_no_selector "li[data-view-id='#{shared.id}'] .mensa-table__views__option-menu"
    assert_selector "li[data-view-id='#{shared.id}'] .mensa-table__views__option-system"
  end

  test "the view shown is the option marked selected, for the page around the table to style by" do
    table = Mensa.for_name(:users)
    table.original_view_context = vc_test_controller.view_context

    render_inline(Mensa::Views::Component.new(table: table))

    assert_selector "li[role=option][data-view-id='default'][aria-selected=true]"
    assert_no_selector "li[role=option][aria-selected=true]:not([data-view-id='default'])"
  end
end
