require "test_helper"

class AdaptersTest < ActiveSupport::TestCase
  test "the adapter follows the connection's adapter name" do
    assert_equal Mensa::Adapters::Postgresql, Mensa::Adapters.adapter_class("PostgreSQL")
    assert_equal Mensa::Adapters::Postgresql, Mensa::Adapters.adapter_class("PostGIS")
    assert_equal Mensa::Adapters::Mysql, Mensa::Adapters.adapter_class("Mysql2")
    assert_equal Mensa::Adapters::Mysql, Mensa::Adapters.adapter_class("Trilogy")
    assert_equal Mensa::Adapters::Mariadb, Mensa::Adapters.adapter_class("Trilogy", mariadb: true)
    assert_equal Mensa::Adapters::Sqlite, Mensa::Adapters.adapter_class("SQLite")
    assert_equal Mensa::Adapters::Base, Mensa::Adapters.adapter_class("SQLServer")
  end

  test "the dummy app's tables are PostgreSQL's, with fuzzy search" do
    table = UsersTable.new
    assert_instance_of Mensa::Adapters::Postgresql, table.adapter
    assert table.adapter.fuzzy_search?
  end

  test "Mensa's JSON columns are JSON in Ruby, also where the database stores text" do
    assert_equal :json, Mensa::Export.attribute_types["config"].type
    assert_equal :json, Mensa::TableView.attribute_types["config"].type
  end

  # The SQL it writes; test/adapters/mysql_test.rb runs it against MySQL
  test "MySQL casts to CHAR, has no NULLS LAST, || nor a literal JSON default" do
    adapter = Mensa::Adapters::Mysql.new(nil)

    assert_equal "CAST((users.age) AS CHAR)", adapter.text("users.age")
    assert_equal "LOWER(name) LIKE LOWER(:value)", adapter.matches("name", ":value")
    assert_equal "LOWER(name) NOT LIKE LOWER(:value)", adapter.does_not_match("name", ":value")
    assert_equal "(name) IS NULL, name desc", adapter.order("name", "desc")
    assert_equal "CAST(LPAD(sibling_rank, 10, '0') AS CHAR(1010))", adapter.tree_path("sibling_rank")
    assert_equal "CONCAT(path, LPAD(sibling_rank, 10, '0'))", adapter.tree_path_append("path", "sibling_rank")
    assert_equal %(COALESCE(JSON_EXTRACT(config, '$.params'), JSON_OBJECT()) = CAST('{"a":"1"}' AS JSON)), adapter.json_key_equals("config", "params", {"a" => "1"})
    assert_nil adapter.json_default({})
    assert_not adapter.fuzzy_search?
  end
end
