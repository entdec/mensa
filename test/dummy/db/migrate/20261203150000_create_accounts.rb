# A chart of accounts, accounts and their sub-accounts: the tree tables' example
class CreateAccounts < ActiveRecord::Migration[8.0]
  def change
    create_table :accounts, id: :uuid do |t|
      t.references :parent, type: :uuid, foreign_key: {to_table: :accounts}
      t.integer :position, null: false, default: 0
      t.string :name, null: false
      t.string :code
      t.string :kind
      t.decimal :balance, precision: 12, scale: 2
      t.date :opened_on
      t.timestamps
    end
  end
end
