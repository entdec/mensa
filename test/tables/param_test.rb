require "test_helper"

class ParamUsersTable < Mensa::Base
  model User

  param :customer_id
  param :roles do |roles|
    where(role: roles)
  end
  param :customer_name, label: ->(name) { "Customer #{name}" } do |name, params|
    joins(:customer).where(customers: {name: name})
  end

  param :admin do |admin|
    ActiveModel::Type::Boolean.new.cast(admin) ? where(role: "admin") : where.not(role: "admin")
  end
  param :customer, title: "Klant", label: ->(id) { Customer.find(id).name } do |id|
    where(customer_id: id)
  end
  param :client, title: -> { "#{name.to_s.humanize} client" }

  column :email
end

# A table's scope that isn't a relation
class ArrayParamUsersTable < Mensa::Base
  model User

  param :customer_id
  params_required true

  column :email

  scope { User.all.to_a }
end

# A table's definition isn't inherited, so this one declares its param again
class RequiredParamUsersTable < Mensa::Base
  model User

  param :customer_id
  params_required true

  column :email
end

class ParamTest < ViewComponent::TestCase
  def table(table_class, params = {})
    t = table_class.new(params: params)
    t.name = table_class.name.underscore.delete_suffix("_table").to_sym
    t.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    t.original_view_context = vc_test_controller.view_context
    t
  end

  test "a declared param narrows the rows" do
    t = table(ParamUsersTable, customer_id: customers(:asml).id)

    assert_equal [users(:asml_user).id], t.rows.map { it.record.id }
  end

  test "a param with an array value" do
    t = table(ParamUsersTable, roles: ["admin"])

    assert_equal ["admin"], User.where(id: t.rows.map { it.record.id }).distinct.pluck(:role)
    assert_equal User.where(role: "admin").count, t.pagy_details.count
  end

  test "an absent param doesn't narrow" do
    t = table(ParamUsersTable)

    assert_equal User.count, t.pagy_details.count
  end

  test "params_required without any declared param has no rows" do
    assert_empty table(RequiredParamUsersTable).rows
    assert_equal 1, table(RequiredParamUsersTable, customer_id: customers(:asml).id).rows.size
  end

  test "undeclared params stay in params" do
    t = table(ParamUsersTable, other: "1")

    assert_equal "1", t.params[:other]
    assert_empty t.context_params
  end

  test "a param's title and label" do
    param = table(ParamUsersTable, customer_name: "ASML").context_params.sole
    assert_equal User.human_attribute_name(:customer_name), param.title
    assert_equal "Customer ASML", param.label

    param = table(ParamUsersTable, roles: ["admin", "guest"]).context_params.sole
    assert_equal "admin, guest", param.label
  end

  test "a param's title: as given, a string as is, a proc run in the table" do
    assert_equal "Klant", table(ParamUsersTable, customer: customers(:asml).id).context_params.sole.title
    assert_equal "Param users client", table(ParamUsersTable, client: "1").context_params.sole.title
  end

  test "its pill works its label out once" do
    calls = 0
    t = table(ParamUsersTable, customer_name: "ASML")
    t.config[:context_params] = t.config[:context_params].merge(customer_name: {label: ->(name) {
      calls += 1
      name
    }})

    render_inline(Mensa::ParamPill::Component.new(param: t.context_params.sole))

    assert_selector ".mensa-filter-pill--locked .mensa-filter-pill__value", text: "ASML"
    assert_selector ".mensa-filter-pill--locked i.mensa-filter-pill__lock[aria-hidden='true']"
    assert_equal 1, calls
  end

  test "a false param is present, as false or as the \"false\" the endpoints receive" do
    not_admins = User.where.not(role: "admin").count

    [false, "false"].each do |value|
      t = table(ParamUsersTable, admin: value)

      assert_equal [:admin], t.context_params.map(&:name), value.inspect
      assert_equal not_admins, t.pagy_details.count, value.inspect
    end
  end

  test "a blank param isn't present" do
    [nil, "", []].each do |value|
      assert_empty table(ParamUsersTable, admin: value).context_params, value.inspect
    end
  end

  test "params_required with a scope that isn't a relation" do
    assert_equal [], table(ArrayParamUsersTable).context_scope
  end

  test "context narrows navigation and record lookup" do
    t = table(ParamUsersTable, customer_id: customers(:asml).id)

    assert_nil t.context_scope.find_by(id: users(:sap_user).id)
  end
end
