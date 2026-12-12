# Mensa's own SQL against a database other than the dummy app's PostgreSQL:
# test/adapters/sqlite_test.rb and mysql_test.rb include these. They make
# their tables (prefix_people, prefix_accounts) with AdapterExamples.define.
module AdapterExamples
  extend ActiveSupport::Concern

  # Models <Prefix>Person and <Prefix>Account on the record class's database
  # and tables <Prefix>PeopleTable and <Prefix>AccountsTable on them. label is
  # an attribute that isn't text: a name and a score.
  def self.define(prefix, record_class, label:)
    connection = record_class.connection
    connection.create_table(:"#{prefix}_people", force: true) do |t|
      t.string :name
      t.string :city
      t.integer :score
    end
    connection.create_table(:"#{prefix}_accounts", force: true) do |t|
      t.string :name
      t.string :kind
      t.integer :parent_id
      t.integer :position
    end

    namespace = prefix.camelize
    person = Object.const_set(:"#{namespace}Person", Class.new(record_class) { self.table_name = "#{prefix}_people" })
    account = Object.const_set(:"#{namespace}Account", Class.new(record_class) { self.table_name = "#{prefix}_accounts" })

    Object.const_set(:"#{namespace}PeopleTable", Class.new(Mensa::Base) {
      definition do
        model person

        column(:name)
        column(:city) do
          groupable true
          filter
        end
        column(:score)
        column(:label) do
          attribute label
          filter
        end
      end
    })

    Object.const_set(:"#{namespace}AccountsTable", Class.new(Mensa::Base) {
      definition do
        model account

        tree parent: :parent_id, position: :position

        column(:name)
        column(:kind) do
          filter
        end
      end
    })
  end

  MIGRATIONS = %w[
    20240201184752_create_mensa_table_views
    20251112143558_add_description_to_table_view
    20260604120000_create_mensa_exports
  ].freeze

  included do
    # MySQL commits on a change to the schema, which ends the test's
    # transaction, so each test starts from empty tables
    setup do
      person_class.delete_all
      account_class.delete_all

      person_class.create!(name: "Anna", city: "Utrecht", score: 3)
      person_class.create!(name: "bram", city: nil, score: 1)
      person_class.create!(name: "Cees", city: "Amsterdam", score: 2)
      person_class.create!(name: "100%_done", city: "Delft", score: 4)

      assets = account_class.create!(name: "Assets", kind: "assets", position: 1)
      account_class.create!(name: "Cash", kind: "assets", parent_id: assets.id, position: 2)
      bank = account_class.create!(name: "Bank", kind: "assets", parent_id: assets.id, position: 1)
      account_class.create!(name: "Savings", kind: "assets", parent_id: bank.id)
      account_class.create!(name: "Current", kind: "assets", parent_id: bank.id, position: 1)
      liabilities = account_class.create!(name: "Liabilities", kind: "liabilities", position: 2)
      account_class.create!(name: "Loans", kind: "liabilities", parent_id: liabilities.id)
    end

    test "the adapter is the database's" do
      assert_instance_of adapter_class, people.adapter
    end

    test "search ignores case and takes % and _ literally" do
      assert_equal ["bram"], names(people(query: "BRAM"))
      assert_equal ["100%_done"], names(people(query: "0%_"))
    end

    test "search casts what isn't text" do
      assert_equal ["Anna"], names(people(query: "3)"))
    end

    test "fuzzy search falls back to the basic search" do
      Mensa.config.search = :fuzzy
      assert_equal ["Cees"], names(people(query: "cee"))
    ensure
      Mensa.config.search = :basic
    end

    test "matches and does_not_match ignore case, a row without a value doesn't match" do
      assert_equal ["Amsterdam"], people(filters: {city: {operator: "matches", value: "AMS"}}).rows.map { it.record.city }
      assert_equal ["Anna", "bram", "100%_done"], names(people(filters: {city: {operator: "does_not_match", value: "ams"}}))
      assert_equal ["bram"], names(people(filters: {label: {operator: "matches", value: "BRAM (1"}}))
    end

    test "rows without a value come last in either direction" do
      assert_equal ["Amsterdam", "Delft", "Utrecht", nil], people(order: {city: "asc"}).rows.map { it.record.city }
      assert_equal ["Utrecht", "Delft", "Amsterdam", nil], people(order: {city: "desc"}).rows.map { it.record.city }
    end

    test "groups are sorted with the rows without a value last" do
      table = people(group_by: :city)
      assert_equal ["Amsterdam", "Delft", "Utrecht", nil], table.rows.map { it.record.city }
      assert_equal 4, table.groups.size
    end

    test "a tree is depth first, siblings by position, those without one last" do
      assert_equal ["Assets", "  Bank", "    Current", "    Savings", "  Cash", "Liabilities", "  Loans"], outline(accounts)

      rows = accounts.rows.index_by { it.record.name }
      assert rows["Bank"].children?
      assert_not rows["Cash"].children?
      assert_not rows["Cash"].context?
    end

    test "a filtered tree shows the matches' ancestors, as context" do
      table = accounts(query: "savings")
      assert_equal ["Assets", "  Bank", "    Savings"], outline(table)
      assert table.rows.first.context?
      assert_not table.rows.last.context?

      assert_equal ["Liabilities", "  Loans"], outline(accounts(filters: {kind: {operator: "is", value: "liabilities"}}))
    end

    test "a tree's pages are whole top-level subtrees" do
      assert_equal ["Assets", "Bank", "Current", "Savings", "Cash"], names(accounts(tree_page_size: 5))
      assert_equal ["Liabilities", "Loans"], names(accounts(tree_page_size: 5, page: 2))
    end

    test "previous and next follow the table's order, rows without a value last, and its filters" do
      table = people(order: {city: "asc"})
      anna, bram = person_class.find_by!(name: "Anna"), person_class.find_by!(name: "bram")
      assert_equal "100%_done", table.previous_record(anna).name
      assert_equal "bram", table.next_record(anna).name
      assert_nil table.next_record(bram)

      filtered = people(order: {name: "asc"}, filters: {city: {operator: "matches", value: "e"}})
      assert_equal "Anna", filtered.next_record(person_class.find_by!(name: "100%_done")).name
      assert_nil filtered.previous_record(bram)
      assert_nil filtered.next_record(bram)
    end

    test "previous and next in a tree go depth first, through the rows shown" do
      table = accounts
      assert_equal "Cash", table.next_record(account_class.find_by!(name: "Savings")).name
      assert_equal "Cash", table.previous_record(account_class.find_by!(name: "Liabilities")).name
      assert_equal "Bank", accounts(query: "savings").previous_record(account_class.find_by!(name: "Savings")).name
    end

    test "previous and next take one query for the neighbours, not every row" do
      table = people(order: {score: "asc"})
      cees = person_class.find_by!(name: "Cees")
      queries = []
      counting = ->(*, payload) { queries << payload[:sql] unless payload[:name] == "SCHEMA" || payload[:cached] }

      ActiveSupport::Notifications.subscribed(counting, "sql.active_record") do
        assert_equal "bram", table.previous_record(cees).name
        assert_equal "Anna", table.next_record(cees).name
      end
      assert_equal 1, queries.count { it.include?("LAG(") }
      assert_operator queries.size, :<=, 3
    end

    test "a JSON key is compared as JSON, a missing one as {}" do
      connection.create_table(:"#{prefix}_documents", force: true) { |t| t.json :config }
      connection.execute(%(INSERT INTO #{prefix}_documents (config) VALUES ('{"params":{"a":"1"}}'), ('{}'), ('{"params":{}}')))
      adapter = Mensa::Adapters.for(connection)

      count = ->(value) { connection.select_value("SELECT COUNT(*) FROM #{prefix}_documents WHERE #{adapter.json_key_equals("config", "params", value)}").to_i }
      assert_equal 1, count.call({"a" => "1"})
      assert_equal 2, count.call({})
    ensure
      connection.drop_table(:"#{prefix}_documents", if_exists: true)
    end

    test "Mensa's migrations make text ids, JSON columns and references of the users' id type" do
      MIGRATIONS.each { require Mensa::Engine.root.join("db/migrate/#{it}.rb") }
      drop_mensa_tables
      connection.create_table(:users)

      [CreateMensaTableViews, AddDescriptionToTableView, CreateMensaExports].each do |migration|
        ActiveRecord::Migration.suppress_messages { migration.new.exec_migration(connection, :up) }
      end

      exports = connection.columns(:mensa_exports).index_by(&:name)
      assert_equal :string, exports["id"].type
      assert_equal json_column_type, exports["config"].type
      assert_equal :integer, exports["user_id"].type
      assert_equal connection.columns(:users).first.sql_type, exports["user_id"].sql_type
      assert_equal :string, exports["table_view_id"].type
      assert_equal json_column_type, connection.columns(:mensa_table_views).index_by(&:name)["config"].type
    ensure
      drop_mensa_tables
    end
  end

  def json_column_type = :json

  def person_class = "#{prefix.camelize}Person".constantize

  def account_class = "#{prefix.camelize}Account".constantize

  def connection = person_class.connection

  def people(config = {}) = build("#{prefix.camelize}PeopleTable".constantize, config)

  def accounts(config = {}) = build("#{prefix.camelize}AccountsTable".constantize, config)

  def build(table_class, config)
    table = table_class.new(config)
    table.name = table_class.name.underscore.delete_suffix("_table").to_sym
    table.request = ActionDispatch::Request.new(Rack::MockRequest.env_for("/"))
    table
  end

  def names(table) = table.rows.map { it.record.name }

  def outline(table) = table.rows.map { "#{"  " * it.depth}#{it.record.name}" }

  def drop_mensa_tables
    %i[mensa_exports mensa_table_views users].each { connection.drop_table(it, if_exists: true) }
  end
end
