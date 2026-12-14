require "test_helper"

# The accounts of one kind, with a command
class KindAccountsTable < Mensa::Base
  model Account

  param :kind
  params_required true

  column :name

  command :indent do
    key "Tab"
    process { |account| account.indent! }
  end
end

module Mensa
  module Tables
    class CommandsControllerTest < ActionDispatch::IntegrationTest
      test "create runs the command with the record and renders the rows again" do
        post mensa.table_command_path("accounts", "indent", accounts(:bank)), params: {turbo_frame_id: "accounts-frame"}, as: :json

        assert_response :success
        assert_equal accounts(:cash), accounts(:bank).reload.parent
        assert_equal accounts(:bank).id, response.headers["X-Mensa-Select"]
        assert_includes response.body, %(<turbo-stream action="update" target="accounts-frame">)
      end

      test "create selects the record the command gives, and asks to edit it" do
        post mensa.table_command_path("accounts", "add_below", accounts(:cash)), as: :json

        assert_response :success
        added = Account.find_by(name: "New account")
        assert_equal accounts(:assets), added.parent
        assert_equal 1, added.position
        assert_equal 2, accounts(:bank).reload.position
        assert_equal added.id, response.headers["X-Mensa-Select"]
        assert_equal "true", response.headers["X-Mensa-Edit"]
      end

      test "create doesn't run a command its show doesn't allow" do
        post mensa.table_command_path("accounts", "delete", accounts(:bank)), as: :json

        assert_response :not_found
        assert Account.exists?(accounts(:bank).id)
      end

      test "a command on a record outside the table's context isn't found" do
        path = ->(kind) { Mensa::TableParams.append_to(mensa.table_command_path("kind_accounts", "indent", accounts(:bank)), kind: kind) }

        post path.call("liabilities"), as: :json

        assert_response :not_found
        assert_equal accounts(:assets), accounts(:bank).reload.parent

        post path.call("assets"), as: :json

        assert_response :success
        assert_equal accounts(:cash), accounts(:bank).reload.parent
      end

      test "create is not found for an unknown command" do
        post mensa.table_command_path("accounts", "unknown", accounts(:bank)), as: :json

        assert_response :not_found
      end
    end
  end
end
