class CreateMensaTableViews < ActiveRecord::Migration[7.1]
  def change
    adapter = Mensa::Adapters.for(connection)

    create_table :mensa_table_views, id: adapter.uuid_type do |t|
      t.string :table_name
      t.string :name
      t.column :data, adapter.json_type

      t.references :user, null: true, foreign_key: true, type: adapter.reference_type(:users)

      t.timestamps
    end
    add_index :mensa_table_views, :table_name, unique: false
    add_index :mensa_table_views, :data, using: :gin if adapter.json_type == :jsonb
  end
end
