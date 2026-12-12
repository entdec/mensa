# frozen_string_literal: true

module Mensa
  module Search
    extend ActiveSupport::Concern

    private

    def search(record_scope, query)
      return record_scope if query.blank?
      return record_scope unless record_scope.is_a?(ActiveRecord::Relation)

      # Aggregates (filter having) can't be in a WHERE, and internal columns
      # aren't shown, so a match on them can't be seen
      searchable_attributes = columns.reject { |column| column.internal? || column.filter&.having? }.filter_map(&:attribute_for_condition).uniq
      return record_scope if searchable_attributes.empty?

      @search_order_clause = nil

      if fuzzy_search?
        record_scope, @search_order_clause = adapter.fuzzy_search(record_scope, searchable_attributes, query.to_s)
        record_scope
      else
        basic_search(record_scope, searchable_attributes, query.to_s)
      end
    end

    def basic_search(record_scope, searchable_attributes, query)
      sanitized_query = ActiveRecord::Base.sanitize_sql_like(query)
      conditions = searchable_attributes.map do |attribute|
        adapter.matches(adapter.text(attribute), ":term")
      end.join(" OR ")

      record_scope.where(conditions, term: "%#{sanitized_query}%")
    end

    def search_order_clause
      @search_order_clause
    end

    # Only PostgreSQL with pg_trgm can
    def fuzzy_search?
      Mensa.config.search == :fuzzy && adapter.fuzzy_search?
    end
  end
end
