require "test_helper"
require_relative "adapter_examples"

# Mensa's own SQL on SQLite, in a database in memory next to the dummy app's
class SqliteRecord < ActiveRecord::Base
  self.abstract_class = true
  establish_connection(adapter: "sqlite3", database: ":memory:", pool: 1)
end

# SQLite reserves names starting with sqlite_
AdapterExamples.define("lite", SqliteRecord, label: "name || ' (' || score || ')'")

class SqliteAdapterTest < ActiveSupport::TestCase
  include AdapterExamples

  def prefix = "lite"

  def adapter_class = Mensa::Adapters::Sqlite
end
