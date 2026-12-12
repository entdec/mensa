require "application_system_test_case"

class PlaceholderTest < ApplicationSystemTestCase
  setup do
    visit slow_users_url
    clear_local_storage
  end

  def storage_key = "mensa:rows:" + find(".mensa-table")["data-mensa-table-storage-key-value"]

  # The count is stored when the frame has loaded, a moment after its rows show
  def assert_remembered(count, key = storage_key)
    deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + Capybara.default_max_wait_time
    stored = -> { page.evaluate_script("localStorage.getItem(#{key.to_json})") }
    sleep 0.05 until stored.call == count.to_s || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
    assert_equal count.to_s, stored.call
  end

  test "until its rows arrive a table shows its columns over rows of bars, then its rows" do
    visit slow_users_url

    within ".mensa-table__placeholder" do
      assert_text "First name"
      assert_text "Email"
      assert_selector ".mensa-table__placeholder-rows .mensa-table__placeholder-row", count: 10
    end
    assert_no_selector "tbody tr", wait: 0

    assert_selector "tbody tr", count: 20, wait: 5
    assert_no_selector ".mensa-table__placeholder"
    assert_remembered 20
  end

  test "the placeholder has as many rows as the table had the last time" do
    key = storage_key
    page.execute_script("localStorage.setItem(#{key.to_json}, '3')")
    visit slow_users_url
    assert_selector ".mensa-table__placeholder-rows .mensa-table__placeholder-row", count: 3

    assert_selector "tbody tr", count: 20, wait: 5
    assert_remembered 20, key
    page.execute_script("localStorage.setItem(#{key.to_json}, '14')")
    visit slow_users_url
    assert_selector ".mensa-table__placeholder-rows .mensa-table__placeholder-row", count: 14
  end
end
