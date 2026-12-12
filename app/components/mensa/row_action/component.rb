# frozen_string_literal: true

module Mensa
  module RowAction
    class Component < ::Mensa::ApplicationComponent
      with_collection_parameter :action

      attr_reader :table
      attr_reader :row
      attr_reader :action

      def initialize(table:, row:, action:)
        @table = table
        @row = row
        @action = action
      end

      def href
        if action.process?
          # A Turbo POST link rather than button_to, a table can be inside a host form
          action.process_path(row.record.id, helpers)
        elsif action.link
          table.original_view_context.instance_exec(row.record, &action.link)
        else
          ""
        end
      end

      # The action's link around the block: link_to's output, without
      # working out the same attributes for every row
      def link(&)
        safe_join([action.opening_tag(href, helpers), capture(&), "</a>".html_safe])
      end
    end
  end
end
