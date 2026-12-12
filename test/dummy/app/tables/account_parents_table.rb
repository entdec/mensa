# frozen_string_literal: true

# Accounts as a tree with their parent's name, from a join in the scope
class AccountParentsTable < Mensa::Base
  model Account

  tree parent: :parent_id, position: :position

  column(:name)
  column(:parent_name) do
    attribute "parents_accounts.name"
  end

  def scope = Account.left_joins(:parent)
end
