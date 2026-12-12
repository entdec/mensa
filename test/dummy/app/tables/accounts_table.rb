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
        show ->(account) { AccountsTable.leaf?(account) }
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
      show ->(account) { AccountsTable.leaf?(account) }
      process { |account| account.destroy! && account.siblings.first }
    end

    link { |account| account_path(account) }

    # Whether an account has sub-accounts, selected with the rows rather than
    # asked for each row. Shown or filtered out alike, as an account with any
    # can't be deleted.
    internal :has_children do
      attribute "EXISTS (SELECT 1 FROM accounts children WHERE children.parent_id = accounts.id)"
    end
  end

  # A row's account has has_children; one Mensa finds for a command or an
  # edit doesn't, so it asks
  def self.leaf?(account)
    account.has_attribute?(:has_children) ? !account.has_children : account.children.none?
  end
end
