# frozen_string_literal: true

# A chart of accounts as a tree, edited in its cells, with keys to move
# accounts in it
class AccountsTable < Mensa::Base
  definition do
    model Account

    tree parent: :parent_id, position: :position

    column(:name) do
      editable true
    end
    column(:code) do
      editable true
    end
    column(:kind) do
      editable do
        collection { Account.kinds }
      end
      filter do
        collection { Account.kinds }
      end
    end
    # A total of its sub-accounts' balances, when it has them
    column(:balance) do
      editable do
        show ->(account) { account.children.none? }
      end
    end
    column(:opened_on) do
      editable true
    end

    update do |account, column, value|
      account.update(column => value) || account.errors.full_messages
    end

    command :indent do
      key "Tab"
      process { |account| account.indent! }
    end
    command :outdent do
      key "Shift+Tab"
      process { |account| account.outdent! }
    end
    command :move_up do
      key "Alt+Shift+ArrowUp"
      process { |account| account.move_up! }
    end
    command :move_down do
      key "Alt+Shift+ArrowDown"
      process { |account| account.move_down! }
    end
    command :add_below do
      key "Ctrl+Enter"
      edit true
      process { |account| account.add_below! }
    end
    command :delete do
      key "Ctrl+Delete"
      show ->(account) { account.children.none? }
      process { |account| account.destroy! && account.siblings.first }
    end

    link { |account| account_path(account) }
  end
end
