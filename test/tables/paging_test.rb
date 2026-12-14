require "test_helper"

class PagingUncountedUsersTable < Mensa::Base
  model User

  count false

  column(:email)
  order email: :asc
end

class PagingTest < ViewComponent::TestCase
  def table(table_class, config = {}, path: "/")
    t = table_class.new(config)
    t.name = table_class.name.underscore.delete_suffix("_table").to_sym
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for(path))
    t.original_view_context = vc_test_controller.view_context
    t
  end

  test "a page past the last shows the last page" do
    t = table(TestTable, path: "/?page=99")
    assert_equal t.pagy_details.last, t.pagy_details.page
    assert_not_empty t.rows
    assert_equal User.count - 20 * (t.pagy_details.last - 1), t.rows.size
  end

  test "an uncounted table past its rows goes back to the first page" do
    t = table(PagingUncountedUsersTable, path: "/?page=99")
    assert_equal 1, t.pagy_details.page
    assert_equal [User.count, 20].min, t.rows.size
  end

  test "a tree past its last page shows rows" do
    t = AccountsTable.new({})
    t.name = :accounts
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/?page=99"))
    assert_not_empty t.rows
  end
end
