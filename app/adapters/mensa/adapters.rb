# frozen_string_literal: true

module Mensa
  # The SQL Mensa writes itself that differs between databases, one adapter per
  # database, chosen by the connection of a table's model: PostgreSQL, MySQL,
  # MariaDB and SQLite. Other databases get Base, plain SQL that may or may
  # not work there.
  module Adapters
    module_function

    def for(connection)
      adapter_class(connection&.adapter_name, mariadb: connection.respond_to?(:mariadb?) && connection.mariadb?).new(connection)
    end

    # MariaDB has MySQL's adapter names (mysql2, trilogy), its connection
    # tells it apart
    def adapter_class(adapter_name, mariadb: false)
      case adapter_name.to_s.downcase
      when /postg/ then Postgresql
      when /mysql|trilogy|maria/ then mariadb ? Mariadb : Mysql
      when /sqlite/ then Sqlite
      else Base
      end
    end
  end
end
