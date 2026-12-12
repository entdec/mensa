require "test_helper"
require_relative "adapter_examples"

# Mensa's own SQL on MariaDB, the devcontainer's (MARIADB_URL). Without one
# these don't run.
if ENV["MARIADB_URL"].present?
  class MariadbRecord < ActiveRecord::Base
    self.abstract_class = true
    establish_connection(ENV["MARIADB_URL"])
  end

  AdapterExamples.define("maria", MariadbRecord, label: "CONCAT(name, ' (', score, ')')")

  class MariadbAdapterTest < ActiveSupport::TestCase
    include AdapterExamples

    def prefix = "maria"

    def adapter_class = Mensa::Adapters::Mariadb

    # MariaDB's JSON is text
    def json_column_type = :text
  end
end
