# frozen_string_literal: true

module Mensa
  module Adapters
    # MariaDB 10.2 or newer (recursive queries and window functions). As
    # MySQL, but its JSON is text: there's no CAST to JSON, and text compares
    # the keys' order and spacing too, so two values are equal when each
    # contains the other.
    class Mariadb < Mysql
      def json_key_equals(column_sql, key, value)
        stored = "COALESCE(JSON_EXTRACT(#{column_sql}, #{quote("$.#{key}")}), '{}')"
        given = quote(value.to_json)
        "(JSON_CONTAINS(#{stored}, #{given}) AND JSON_CONTAINS(#{given}, #{stored}))"
      end
    end
  end
end
