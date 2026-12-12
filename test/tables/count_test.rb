require "test_helper"

class UncountedUsersTable < Mensa::Base
  model User

  count false

  column(:email)
  order email: :asc
end

class CountTest < ViewComponent::TestCase
  def table(table_class, config = {}, path: "/")
    t = table_class.new(config)
    t.name = table_class.name.underscore.delete_suffix("_table").to_sym
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for(path))
    t.original_view_context = vc_test_controller.view_context
    t
  end

  def queries
    list = []
    counting = ->(*, payload) { list << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }
    ActiveSupport::Notifications.subscribed(counting, "sql.active_record") { yield }
    list
  end

  def with_logger(slow_count:)
    output = StringIO.new
    logger, threshold = Mensa.config.logger, Mensa.config.slow_count
    Mensa.config.logger = Logger.new(output)
    Mensa.config.slow_count = slow_count
    Mensa::Scope::SLOW_COUNTS.clear
    yield
    output.string
  ensure
    Mensa.config.logger, Mensa.config.slow_count = logger, threshold
    Mensa::Scope::SLOW_COUNTS.clear
  end

  test "a table's rows are counted for its pages" do
    t = table(TestTable)
    assert t.counted?
    assert_equal User.count, t.pagy_details.count
  end

  test "count false pages without counting, and knows whether there's a next page" do
    t = table(UncountedUsersTable)
    assert_not t.counted?
    sql = queries { t.rows }

    assert_empty sql.grep(/COUNT\(/i)
    assert_nil t.pagy_details.count
    assert_equal User.order(:email).limit(t.rows.size).pluck(:email), t.rows.map { it.record.email }
    assert_equal 2, t.pagy_details.last

    last_page = table(UncountedUsersTable, path: "/?page=2")
    assert_equal User.count - t.rows.size, last_page.rows.size
    assert_equal 2, last_page.pagy_details.last
  end

  test "an uncounted table shows its rows without a total" do
    render_inline(Mensa::View::Component.new(table(UncountedUsersTable)))
    assert_text(/Displaying \w+ 1-20/)
    assert_no_text " of #{User.count}"

    href = page.find("a", text: "2")[:href]
    next_page = table(UncountedUsersTable, path: href)
    assert_equal User.order(:email).offset(20).pluck(:email), next_page.rows.map { it.record.email }
  end

  test "an uncounted table without rows shows it's empty" do
    render_inline(Mensa::View::Component.new(table(UncountedUsersTable, {query: "nobody matches this"})))
    assert_selector ".mensa-empty-state"
  end

  test "a table that's slow to count is logged once, with how not to count it" do
    log = with_logger(slow_count: 0) do
      table(TestTable).rows
      table(TestTable).rows
    end
    assert_equal 1, log.scan("Mensa: counting the rows of TestTable took").size
    assert_includes log, "`count false`"
  end

  test "nothing's logged under the threshold, or without one" do
    assert_empty with_logger(slow_count: 60) { table(TestTable).rows }
    assert_empty with_logger(slow_count: nil) { table(TestTable).rows }
  end
end
