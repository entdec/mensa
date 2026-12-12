# frozen_string_literal: true

module Mensa
  module TableRow
    class Component < ::Mensa::ApplicationComponent
      with_collection_parameter :row

      include TablesHelper

      attr_reader :table
      attr_reader :row
      attr_reader :group

      def initialize(table:, row:, group: nil)
        @table = table
        @row = row
        @group = group
      end

      # The row's cells, each on a line
      def cells
        safe_join(table.display_columns.flat_map { |column| [Mensa::Cell.new(row: row, column: column).render(:html), "\n"] })
      end

      def row_attributes
        attributes = row.link_attributes.deep_merge(data: {mensa_id: row.id})
        attributes = attributes.deep_merge(data: {mensa_groups_target: "row", group_key: group.key}) if group
        if table.tree?
          attributes = attributes.deep_merge(data: {mensa_tree_target: "row", mensa_depth: row.depth})
          attributes[:class] = "mensa-table__row--context" if row.context?
        end
        attributes
      end
    end
  end
end
