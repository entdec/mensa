require "test_helper"

module Mensa
  module Tables
    class RowsControllerTest < ActionDispatch::IntegrationTest
      test "update saves the cell's value with the table's update and renders the rows again" do
        patch mensa.table_row_path("accounts", accounts(:cash)), params: {column: "name", value: "Petty cash", turbo_frame_id: "accounts-frame"}, as: :json

        assert_response :success
        assert_equal "Petty cash", accounts(:cash).reload.name
        assert_equal accounts(:cash).id, response.headers["X-Mensa-Select"]
        assert_includes response.body, %(<turbo-stream action="update" target="accounts-frame">)
        assert_includes response.body, "Petty cash"
      end

      test "update answers the errors when it doesn't save" do
        patch mensa.table_row_path("accounts", accounts(:cash)), params: {column: "name", value: ""}, as: :json

        assert_response :unprocessable_content
        assert_equal ["Name can't be blank"], response.parsed_body["errors"]
        assert_equal "Cash", accounts(:cash).reload.name
      end

      test "update only changes columns that are editable" do
        patch mensa.table_row_path("customers", customers(:ahold)), params: {column: "name", value: "Other"}, as: :json

        assert_response :not_found
      end

      test "update only finds records in the table's scope" do
        patch Mensa::TableParams.append_to(mensa.table_row_path("customer_users", users(:sap_user)), customer_id: customers(:ahold).id), params: {column: "first_name", value: "X"}, as: :json

        assert_response :not_found
      end

      test "update doesn't change a cell its show doesn't allow" do
        patch mensa.table_row_path("accounts", accounts(:assets)), params: {column: "balance", value: "1"}, as: :json

        assert_response :not_found
      end
    end
  end
end
