require "application_system_test_case"
require "csv"
require "net/http"

# CustomerUsersTable has no rows without params[:customer_id], so these
# tests fail if the params don't reach the filter and export endpoints.
class CustomerUsersTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  setup do
    clear_enqueued_jobs
    clear_performed_jobs
    @customer = customers(:asml)
    @table_params = {customer_id: @customer.id}
  end

  teardown do
    clear_enqueued_jobs
    clear_performed_jobs
    Mensa::Export.destroy_all
  end

  test "renders only the customer's users" do
    visit customer_users_url(customer_id: @customer.id)

    assert_selector "tbody tr", count: @customer.users.count, wait: 10
    assert_selector "tbody", text: users(:asml_user).last_name
    assert_no_selector "tbody", text: users(:sap_user).last_name
  end

  test "runs a row action's process with the record" do
    user = users(:ahold_user)
    visit customer_users_url(customer_id: user.customer_id)
    assert_selector "tbody tr", wait: 10

    find("tbody a.action[title='Make admin']").click

    assert_no_selector "tbody a.action[title='Make admin']", wait: 5
    assert_equal "admin", user.reload.role
  end

  test "filters a table that needs params" do
    visit customer_users_url(customer_id: @customer.id)
    assert_selector "tbody tr", wait: 10

    find(".mensa-table__search-bar__input").click
    find("[data-filter-column-name='role']", wait: 3).click
    find("[data-mensa-add-filter-target='valueOption'][data-value='admin']", wait: 3).click

    assert_selector ".mensa-filter-pill", wait: 3
    assert_selector "tbody tr", count: @customer.users.where(role: "admin").count, wait: 3
  end

  test "the customer's pill is behind the eye and can't be removed" do
    visit customer_users_url(customer_id: @customer.id)
    assert_selector "tbody tr", count: @customer.users.count, wait: 10
    assert_no_selector ".mensa-filter-pill--locked"

    find("[data-mensa-table-target='eyeButton']").click

    assert_selector ".mensa-filter-pill--locked", text: @customer.name, wait: 3
    chip_background = -> { page.evaluate_script("getComputedStyle(document.querySelector('.mensa-filter-pill--locked .mensa-filter-pill__chip')).backgroundColor") }
    background = chip_background.call
    find(".mensa-filter-pill--locked").hover
    # Hovering it changes nothing, whatever order the stylesheets come in
    sleep 0.3 # its chip's transition
    assert_equal background, chip_background.call
    assert_no_selector ".mensa-filter-pill--locked .mensa-filter-pill__remove"
    assert_selector "tbody tr", count: @customer.users.count
  end

  test "clearing filters keeps the customer" do
    visit customer_users_url(customer_id: @customer.id)
    assert_selector "tbody tr", wait: 10

    find(".mensa-table__search-bar__input").click
    find("[data-filter-column-name='role']", wait: 3).click
    find("[data-mensa-add-filter-target='valueOption'][data-value='admin']", wait: 3).click
    assert_selector "tbody tr", count: @customer.users.where(role: "admin").count, wait: 3

    find("[data-action='mensa-table#cancelFiltersAndSearch']", match: :first, wait: 3).click

    assert_selector "tbody tr", count: @customer.users.count, wait: 5
    assert_no_selector "tbody", text: users(:sap_user).last_name
  end

  test "a sort on one customer's users isn't carried to another's" do
    other = customers(:sap)
    visit customer_users_url(customer_id: @customer.id)
    clear_local_storage
    visit customer_users_url(customer_id: @customer.id)
    assert_selector "tbody tr", wait: 10
    state_key = find(".mensa-table")["data-mensa-table-state-key-value"]

    find("thead a", text: "First name").click
    # Sorted ascending, the header's link sorts descending next
    assert_selector "thead a[href*='order%5Bfirst_name%5D=desc']", text: "First name", wait: 5

    visit customer_users_url(customer_id: other.id)
    assert_selector "tbody tr", count: other.users.count, wait: 10

    # Unsorted, the header's link sorts ascending
    assert_selector "thead a[href*='order%5Bfirst_name%5D=asc']", text: "First name"
    # Without state to replay, the frame loads from its src
    frame_src = CGI.unescape(find("turbo-frame[src]")["src"])
    assert_not_includes frame_src, "order["
    order_keys = page.evaluate_script("Object.keys(localStorage)").grep(/\Amensa:order:/)
    assert state_key.present?
    assert_equal ["mensa:order:#{state_key}"], order_keys
  end

  test "hidden columns are shared across customers" do
    other = customers(:sap)
    visit customer_users_url(customer_id: @customer.id)
    clear_local_storage
    visit customer_users_url(customer_id: @customer.id)
    assert_selector "tbody tr", wait: 10

    find("[data-controller='mensa-column-customizer'] button.mensa-table__control_bar__button").click
    assert_selector ".mensa-table__column_customizer__popover:not(.hidden)", wait: 3
    within("[data-column-name='role']") { find(".mensa-table__column_customizer__visibility").click }
    assert_no_selector "thead th", text: "Role", wait: 3
    find("body").click

    visit customer_users_url(customer_id: other.id)
    assert_selector "tbody tr", count: other.users.count, wait: 10
    assert_no_selector "thead th", text: "Role"
  end

  test "exports all rows of a table that needs params" do
    export = create_export(scope: "all")

    assert_equal({"customer_id" => @customer.id}, export.table_params)
    rows = CSV.parse(download_response.body)
    assert_equal @customer.users.count, rows.length - 1
  end

  test "exports the current page of a table that needs params" do
    export = create_export(scope: "current_page")

    assert_equal "current_page", export.scope
    rows = CSV.parse(download_response.body)
    assert_equal @customer.users.count, rows.length - 1
  end

  private

  def create_export(scope:)
    visit customer_users_url(customer_id: @customer.id)
    assert_selector "tbody tr", wait: 10

    find("[data-action='mensa-table#export']").click
    assert_selector "dialog.mensa-table__export-dialog[open]", wait: 10
    within "dialog.mensa-table__export-dialog" do
      find("input[data-mensa-export-field='scope'][value='#{scope}']").choose
      find("input[data-mensa-export-field='export_format'][value='plain_csv']").choose
      find("button[data-action='mensa-table#confirmExport']").click
    end

    export = wait_for_export
    perform_enqueued_jobs
    export.reload
    assert export.completed?
    export
  end

  def wait_for_export
    deadline = Capybara.default_max_wait_time.seconds.from_now

    loop do
      export = Mensa::Export.for_table("customer_users", params: @table_params).recent.first
      return export if export
      raise "Timed out waiting for the customer_users export to be created" if Time.current >= deadline

      sleep 0.05
    end
  end

  def download_response
    link = find(".mensa-table__export-dialog__download", text: /Download|Downloaden/, wait: 10)
    Net::HTTP.get_response(URI.join(page.current_url, link[:href]))
  end
end
