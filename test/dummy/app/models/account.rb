# An account in a chart of accounts, with its sub-accounts: a tree by parent,
# siblings by position. Moving one keeps its siblings' positions 0, 1, 2 …
class Account < ApplicationRecord
  KINDS = %w[assets liabilities equity income expenses].freeze

  belongs_to :parent, class_name: "Account", optional: true
  has_many :children, -> { order(:position) }, class_name: "Account", foreign_key: :parent_id, inverse_of: :parent, dependent: :destroy

  validates :name, presence: true
  validates :kind, inclusion: {in: KINDS}, allow_blank: true

  def self.kinds = KINDS.map { [it.humanize, it] }

  # Under the sibling before it, as its last sub-account
  def indent!
    previous = siblings.where(position: ...position).last
    previous && move_to!(previous.id, previous.children.count)
  end

  # Out of its parent, right after it
  def outdent!
    parent && move_to!(parent.parent_id, parent.position + 1)
  end

  def move_up!
    position.positive? && move_to!(parent_id, position - 1)
  end

  def move_down!
    position < siblings.count && move_to!(parent_id, position + 1)
  end

  # A new account right after it
  def add_below!
    transaction do
      account = Account.create!(name: "New account", parent_id: parent_id, kind: kind, position: position + 1)
      Account.renumber(Account.where(parent_id: parent_id).where.not(id: account.id).order(:position).to_a.insert(position + 1, account))
      account
    end
  end

  def siblings = Account.where(parent_id: parent_id).where.not(id: id).order(:position)

  def self.renumber(accounts)
    accounts.each_with_index { |account, index| account.update_column(:position, index) unless account.position == index }
  end

  private

  def move_to!(new_parent_id, new_position)
    transaction do
      Account.renumber(siblings.to_a)
      others = Account.where(parent_id: new_parent_id).where.not(id: id).order(:position).to_a
      update!(parent_id: new_parent_id)
      Account.renumber(others.insert(new_position.clamp(0, others.size), self))
    end
    self
  end
end
