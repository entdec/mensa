# frozen_string_literal: true

require "test_helper"

class FilterPillListComponentTest < ViewComponent::TestCase
  class NoFilterColumnsTable < Mensa::Base
    model User

    column(:first_name) do
      filter false
    end

    column(:last_name) do
      filter false
    end
  end

  class CollectionFilterTable < Mensa::Base
    model User

    column(:role) do
      filter do
        collection [["Admin", "admin"], ["User", "user"], ["Guest", "guest"]]
        multiple true
      end
    end
  end

  class RolesParamTable < Mensa::Base
    model User

    param :roles do |roles|
      where(role: roles)
    end

    column(:first_name)

    scope { User.all }
  end

  test "a context param shows as a locked pill" do
    table = CustomerUsersTable.new(params: {customer_id: customers(:asml).id})

    render_inline(Mensa::FilterPillList::Component.new(table: table))

    assert_selector ".mensa-filter-pill--locked[data-view-filter='true']", text: "ASML"
    assert_no_selector ".mensa-filter-pill--locked .mensa-filter-pill__remove"
    assert_no_selector ".mensa-filter-pill--locked[data-controller]"
    assert_no_selector ".mensa-filter-pill--locked [data-action]"
  end

  test "an array param's pill lists its values" do
    table = RolesParamTable.new(params: {roles: ["admin", "guest"]})

    render_inline(Mensa::FilterPillList::Component.new(table: table))

    assert_selector ".mensa-filter-pill--locked .mensa-filter-pill__value", text: "admin, guest"
  end

  test "renders search and filter placeholder when filterable columns exist" do
    table = TestTable.new({})

    render_inline(Mensa::FilterPillList::Component.new(table: table))

    assert_selector "input.mensa-table__search-bar__input[placeholder='Search and filter']"
    assert_selector ".mensa-table__add_filter__trigger"
  end

  test "renders search-only placeholder and hides add-filter when no filterable columns exist" do
    table = NoFilterColumnsTable.new({})

    render_inline(Mensa::FilterPillList::Component.new(table: table))

    assert_selector "input.mensa-table__search-bar__input[placeholder='Search']"
    assert_no_selector ".mensa-table__add_filter__trigger"
  end

  test "renders collection labels in filter pills" do
    table = CollectionFilterTable.new(filters: {role: {value: ["admin", "user"]}})

    render_inline(Mensa::FilterPillList::Component.new(table: table))

    assert_selector ".mensa-filter-pill__value", text: "Admin, User"
    assert_no_selector ".mensa-filter-pill__value", text: "admin, user"
  end

  test "fills the search field with the table's query, not the request's" do
    with_request_url "/users/1?query=other" do
      render_inline(Mensa::FilterPillList::Component.new(table: TestTable.new({})))
      assert_selector "input.mensa-table__search-bar__input[value='']"

      render_inline(Mensa::FilterPillList::Component.new(table: TestTable.new(query: "mine")))
      assert_selector "input.mensa-table__search-bar__input[value='mine']"
    end
  end

  test "scopes its outlets to its own table" do
    table = TestTable.new(turbo_frame_id: "users-abc")

    render_inline(Mensa::FilterPillList::Component.new(table: table))

    list = page.find("#mensa-filter-pill-list-users-abc")
    assert_equal "#mensa-filter-pill-list-users-abc .mensa-filter-pill", list["data-mensa-filter-pill-list-mensa-filter-pill-outlet"]
    assert_equal "#mensa-filter-pill-list-users-abc [data-controller=mensa-add-filter]", list["data-mensa-filter-pill-list-mensa-add-filter-outlet"]
  end
end
