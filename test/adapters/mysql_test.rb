require "test_helper"
require_relative "adapter_examples"

# Mensa's own SQL on MySQL, the devcontainer's (MYSQL_URL). Without one these
# don't run.
if ENV["MYSQL_URL"].present?
  class MysqlRecord < ActiveRecord::Base
    self.abstract_class = true
    establish_connection(ENV["MYSQL_URL"])
  end

  AdapterExamples.define("my", MysqlRecord, label: "CONCAT(name, ' (', score, ')')")

  class MysqlAdapterTest < ActiveSupport::TestCase
    include AdapterExamples

    def prefix = "my"

    def adapter_class = Mensa::Adapters::Mysql
  end
end
