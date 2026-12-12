# frozen_string_literal: true

module Mensa
  module Adapters
    # MySQL 8 (recursive queries and window functions). A backslash
    # is LIKE's escape already, and starts an escape in a string too, so there's
    # no ESCAPE clause.
    class Mysql < Base
      def text(sql)
        "CAST((#{sql}) AS CHAR)"
      end

      def matches(sql, placeholder)
        "LOWER(#{sql}) LIKE LOWER(#{placeholder})"
      end

      def does_not_match(sql, placeholder)
        "LOWER(#{sql}) NOT LIKE LOWER(#{placeholder})"
      end

      # A recursive query's columns are as wide as its first rows' are, so the
      # path is made as wide as the deepest tree's
      def tree_path(rank)
        "CAST(#{padded(rank)} AS CHAR(#{PATH_RANK_DIGITS * (Mensa::Tree::MAX_DEPTH + 1)}))"
      end

      # || is OR in MySQL
      def tree_path_append(path, rank)
        "CONCAT(#{path}, #{padded(rank)})"
      end

      def json_key_equals(column_sql, key, value)
        "COALESCE(JSON_EXTRACT(#{column_sql}, #{quote("$.#{key}")}), JSON_OBJECT()) = CAST(#{quote(value.to_json)} AS JSON)"
      end

      # MySQL doesn't take a literal default for a JSON column
      def json_default(_value)
        nil
      end

      private

      def padded(rank)
        "LPAD(#{rank}, #{PATH_RANK_DIGITS}, '0')"
      end
    end
  end
end
