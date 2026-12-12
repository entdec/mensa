# frozen_string_literal: true

module Mensa
  module Adapters
    # PostgreSQL, the only one with fuzzy search (pg_trgm)
    class Postgresql < Base
      def matches(sql, placeholder)
        "#{sql} ILIKE #{placeholder}"
      end

      def does_not_match(sql, placeholder)
        "#{sql} NOT ILIKE #{placeholder}"
      end

      def order(sql, direction)
        "#{sql} #{direction} NULLS LAST"
      end

      def fuzzy_search?
        return connection.extension_enabled?("pg_trgm") if connection.respond_to?(:extension_enabled?)

        connection.select_value("SELECT 1 FROM pg_extension WHERE extname = 'pg_trgm' LIMIT 1").present?
      rescue
        false
      end

      # The rows whose attributes are like the query, or contain it, most
      # alike first. Returns the relation and that order.
      def fuzzy_search(relation, attributes, query)
        term = "%#{ActiveRecord::Base.sanitize_sql_like(query)}%"
        text = attributes.map { |attribute| "COALESCE(#{text(attribute)}, '')" }.join(", ")
        text = "CONCAT_WS(' ', #{text})"
        score = "similarity(#{text}, #{connection.quote(query)})"
        order = "#{score} DESC"

        relation = relation
          .select(Arel.sql("#{score} AS mensa_search_score"))
          .where("#{text} % :query OR #{matches(text, ":term")}", query: query, term: term)
          .order(Arel.sql(order))
        [relation, order]
      end

      def tree_path(rank)
        "ARRAY[#{rank}]"
      end

      def tree_path_append(path, rank)
        "#{path} || #{rank}"
      end

      def null_integer
        "NULL::integer"
      end

      def json_key_equals(column_sql, key, value)
        "COALESCE(#{column_sql} -> #{quote(key)}, '{}'::jsonb) = #{quote(value.to_json)}::jsonb"
      end

      def read_only_transaction!
        connection.execute("SET LOCAL transaction_read_only = on")
      end

      def json_type
        :jsonb
      end

      def uuid_type
        :uuid
      end
    end
  end
end
