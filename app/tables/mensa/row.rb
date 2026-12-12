# frozen_string_literal: true

module Mensa
  class Row
    attr_reader :table, :view_context, :record

    def initialize(table, record)
      @table = table
      @record = record
    end

    # A model method is only called when the column asks for one with
    # `method`, otherwise the value is what was selected under the column's
    # name, so a model method with the same name doesn't shadow it
    def value(column)
      if column.value_method
        record.public_send(column.value_method)
      elsif record.has_attribute?(column.name)
        record[column.name]
      end
    end

    # The value of the group column, when the table is grouped
    def group_value
      record[Mensa::Grouping::GROUP_VALUE_ALIAS] if record.respond_to?(:has_attribute?) && record.has_attribute?(Mensa::Grouping::GROUP_VALUE_ALIAS)
    end

    # In a tree, how deep it is: 0 at the top
    def depth
      tree_value(:depth).to_i
    end

    # In a tree, whether it has children shown
    def children?
      tree_flag(:children) == true
    end

    # In a filtered tree, whether it's there only as an ancestor of a match
    def context?
      table.tree? && tree_flag(:matched) == false
    end

    def id
      record.id if record.respond_to?(:id)
    end

    def link_attributes
      return {} unless link

      {href: link, data: {controller: "mensa-link", action: "click->mensa-link#follow tap->mensa-link#follow"}}
    end

    def link
      return @link if defined?(@link)

      @link = table.link && append_navigation_context(table.original_view_context.instance_exec(record, &table.link))
    end

    private

    def tree_value(name)
      key = "mensa_tree_#{name}"
      record[key] if record.respond_to?(:has_attribute?) && record.has_attribute?(key)
    end

    # MySQL and SQLite give a boolean as 1 or 0
    def tree_flag(name)
      ActiveModel::Type::Boolean.new.cast(tree_value(name))
    end

    # The table's state, for the page it links to to step through its records, when that page's controller reads it
    # (Mensa::TableNavigation); else the link as it is
    def append_navigation_context(url)
      return url if url.blank? || !table.navigation_for?(url)

      # A link without a query of its own, as most are, only gets the table's
      query = table.navigation_query
      return query.empty? ? url : "#{url}?#{query}" unless url.match?(/[?#]/)

      uri = URI.parse(url)
      existing_query = Rack::Utils.parse_nested_query(uri.query)
      merged_query = table.navigation_context.deep_stringify_keys.deep_merge(existing_query)
      query_string = merged_query.to_query
      uri.query = query_string.presence
      uri.to_s
    rescue URI::InvalidURIError
      url
    end
  end
end
