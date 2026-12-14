require "test_helper"

class StartFiltersTest < ViewComponent::TestCase
  START = {_filters: {role: {value: "admin"}}}

  def table(config = {})
    view = Mensa.for_name(:users, config).default_system_view
    t = Mensa.for_name(:users, view.config.deep_symbolize_keys.merge(config))
    t.table_view = view
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    t.original_view_context = vc_test_controller.view_context
    t
  end

  test "starting filters are the default view's filters" do
    t = Mensa.for_name(:users, params: START)

    assert_equal "admin", t.default_system_view.config[:filters][:role][:value]
    assert_not t.params.key?(:_filters)
    assert_equal({role: {value: "admin"}}, t.start_filters)
  end

  test "the table component starts with them as hidden view filters" do
    component = Mensa::Table::Component.new(:users, filters: {role: {value: "admin"}}, original_view_context: vc_test_controller.view_context)
    render_inline(component)

    assert_selector ".mensa-filter-pill[data-view-filter='true'][data-mensa-filter-pill-column-name-value='role']"

    t = component.table
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    render_inline(Mensa::View::Component.new(t))

    admins = User.where(role: "admin").count
    assert_operator admins, :>, 0
    assert_selector "tbody tr", count: admins
    assert_equal ["admin"], t.rows.map { it.record.role }.uniq
  end

  test "they travel to the endpoints" do
    t = table(params: START)

    assert_includes t.path_with_params("/x"), "params%5B_filters%5D%5Brole%5D%5Bvalue%5D=admin"
    assert_includes t.path, "params%5B_filters%5D%5Brole%5D%5Bvalue%5D=admin"
    assert_equal({role: {value: "admin"}}, t.navigation_context[:params][:_filters])
  end

  test "its exports are those of the params the export endpoint receives" do
    component = Mensa::Table::Component.new(:users, filters: {role: {value: "admin"}}, original_view_context: vc_test_controller.view_context)
    render_inline(component)

    received = Mensa::TableParams.normalize({_filters: {role: {value: "admin"}}})
    assert_selector "##{Mensa::Export.badge_dom_id(:users, component.table.current_user, params: received)}", visible: :all
  end

  test "removing a starting filter is remembered as a change" do
    t = table(params: START, filters: {})

    assert_empty t.active_filters
    assert t.filters_customized?
  end

  test "untouched starting filters aren't a change" do
    t = table(params: START)

    assert_equal [:role], t.active_filters.map { it.column.name }
    assert_not t.filters_customized?
  end

  test "a starting filter with values that aren't strings is a view filter" do
    component = Mensa::Table::Component.new(:users, filters: {role: {operator: :is, value: :admin}}, original_view_context: vc_test_controller.view_context)
    render_inline(component)

    assert_selector ".mensa-filter-pill[data-view-filter='true'][data-mensa-filter-pill-column-name-value='role']"
    assert_not component.table.filters_customized?
  end

  test "a starting filter on an unknown or unfilterable column is ignored" do
    t = table(params: {_filters: {nope: {value: 1}}})

    assert_empty t.active_filters
    assert_not t.filters_customized?
  end
end

class StartFiltersRequestTest < ActionDispatch::IntegrationTest
  test "a table rebuilt from a request has its starting filters" do
    get mensa.table_path(:users), params: {params: {_filters: {role: {value: "admin"}}}}

    assert_response :success
    t = controller.instance_variable_get(:@table)
    assert_equal({role: {value: "admin"}}, t.start_filters)
    assert_not t.params.key?(:_filters)
    assert_not t.filters_customized?
    assert_equal ["admin"], t.rows.map { it.record.role }.uniq
  end
end

class StartFiltersRoundTripTest < ActionDispatch::IntegrationTest
  test "a starting filter with values that aren't strings is a view filter after the endpoints' round trip" do
    get Mensa::TableParams.append_to(mensa.table_path(:users), _filters: {role: {operator: :is, value: :admin}})

    assert_response :success
    t = controller.instance_variable_get(:@table)
    assert_equal({role: {operator: "is", value: "admin"}}, t.start_filters)
    assert_not t.filters_customized?
    assert Mensa::FilterPill::Component.new(filter: t.active_filters.sole).view_filter?
  end
end
