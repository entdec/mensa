# frozen_string_literal: true

module Mensa
  module Adapters
    # Plain SQL, which the adapters for each database change where theirs
    # differs. Patterns are escaped by ActiveRecord's sanitize_sql_like, with
    # a backslash.
    class Base
      # The deepest a tree goes (Mensa::Tree::MAX_DEPTH) sets the longest path
      PATH_RANK_DIGITS = 10

      attr_reader :connection

      def initialize(connection)
        @connection = connection
      end

      # An expression as text, to compare it with a pattern
      def text(sql)
        "CAST((#{sql}) AS text)"
      end

      # Whether an expression contains the pattern bound to placeholder (e.g.
      # ":value"), ignoring case
      def matches(sql, placeholder)
        "LOWER(#{sql}) LIKE LOWER(#{placeholder}) ESCAPE '\\'"
      end

      def does_not_match(sql, placeholder)
        "LOWER(#{sql}) NOT LIKE LOWER(#{placeholder}) ESCAPE '\\'"
      end

      # An ORDER BY term with rows without a value last, whatever the direction
      def order(sql, direction)
        "(#{sql}) IS NULL, #{sql} #{direction}"
      end

      # Search ranked by similarity, when the database can (PostgreSQL with
      # pg_trgm)
      def fuzzy_search?
        false
      end

      # A tree's path is its rows' ranks among their siblings, from the top
      # down, as something that sorts depth first. Here digits, padded
      def tree_path(rank)
        "printf('%0#{PATH_RANK_DIGITS}d', #{rank})"
      end

      def tree_path_append(path, rank)
        "#{path} || #{tree_path(rank)}"
      end

      # A position for a tree without one
      def null_integer
        "NULL"
      end

      # Whether the value under key of a JSON column is the given hash, a
      # missing one counting as {}
      def json_key_equals(column_sql, key, value)
        "COALESCE(json_extract(#{column_sql}, #{quote("$.#{key}")}), '{}') = json(#{quote(value.to_json)})"
      end

      # Makes the current transaction read only, as far as the database can
      def read_only_transaction!
      end

      # The column type of JSON and of an id that's a UUID, for Mensa's tables
      def json_type
        :json
      end

      def uuid_type
        :string
      end

      # A JSON column's default, when the database allows one
      def json_default(value)
        value
      end

      # The type of a column referencing table, from the type of its primary
      # key, or a UUID's when it isn't there (yet)
      def reference_type(table)
        return uuid_type unless connection.table_exists?(table)

        primary_key = connection.primary_key(table).to_s
        column = connection.columns(table).find { |candidate| candidate.name == primary_key }
        return uuid_type unless column
        return column.type unless column.type == :integer

        (column.sql_type.to_s.downcase.include?("bigint") || column.limit.to_i >= 8) ? :bigint : :integer
      end

      private

      def quote(value)
        connection ? connection.quote(value) : "'#{value.to_s.gsub("'", "''")}'"
      end
    end
  end
end
