require "application_system_test_case"

# /admin_users starts its table with filters: {role: {value: "admin"}}
class StartFiltersSystemTest < ApplicationSystemTestCase
  setup do
    visit admin_users_url
    clear_local_storage
  end

  test "a starting filter is a view filter that can be removed, and reset brings it back" do
    visit admin_users_url
    admins = User.where(role: "admin").count

    assert_selector "tbody tr", count: admins, wait: 10
    assert_selector ".mensa-filter-pill[data-view-filter='true']", visible: :all
    assert_no_selector ".mensa-filter-pill[data-view-filter='true']"
    assert_selector ".mensa-table__save-reset.hidden", visible: :all

    find("[data-mensa-table-target='eyeButton']").click
    assert_selector ".mensa-filter-pill[data-view-filter='true'] .mensa-filter-pill__column", text: "Role", wait: 3

    find(".mensa-filter-pill[data-view-filter='true']").hover
    find(".mensa-filter-pill__remove").click

    assert_no_selector ".mensa-filter-pill", wait: 3
    assert_selector "tbody tr", count: [User.count, 20].min, wait: 3
    assert_selector ".mensa-table__save-reset:not(.hidden)", wait: 3

    find("[data-action='mensa-table#cancelFiltersAndSearch']").click

    assert_selector "tbody tr", count: admins, wait: 5
    assert_selector ".mensa-filter-pill[data-view-filter='true']", visible: :all
    assert_selector ".mensa-table__save-reset.hidden", visible: :all, wait: 3
  end

  test "filters changed on a page aren't replayed on a page starting it with other filters" do
    visit admin_users_url
    admins = User.where(role: "admin").count
    assert_selector "tbody tr", count: admins, wait: 10
    admin_key = find(".mensa-table")["data-mensa-table-state-key-value"]

    find("[data-mensa-table-target='eyeButton']").click
    find(".mensa-filter-pill[data-view-filter='true']", wait: 3).hover
    find(".mensa-filter-pill__remove").click
    assert_selector "tbody tr", count: [User.count, 20].min, wait: 3

    visit admin_users_url(role: "user")
    users = User.where(role: "user").count
    assert_selector "tbody tr", count: [users, 20].min, wait: 10
    # Its starting filter, not the first page's removal of it
    assert_selector ".mensa-filter-pill[data-view-filter='true'][data-mensa-filter-pill-column-name-value='role']", visible: :all
    assert_not_equal admin_key, find(".mensa-table")["data-mensa-table-state-key-value"]
    assert_selector ".mensa-table__save-reset.hidden", visible: :all
  end
end
