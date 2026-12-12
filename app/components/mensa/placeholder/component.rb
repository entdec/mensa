# frozen_string_literal: true

module Mensa
  # What a table shows until its rows arrive: its columns' names over rows of
  # bars, so the page has the table's shape and room for it. Not a <table>:
  # what waits for a table's rows (tests, an app's own scripts) looks for
  # tbody, tr and td, and would find these too early.
  module Placeholder
    class Component < ::Mensa::ApplicationComponent
      # Rows before the browser has seen the table: it remembers how many came
      ROWS = 10
      # Widths of the bars, in a cycle, so they don't line up
      WIDTHS = [70, 45, 85, 60, 50, 75].freeze

      attr_reader :table

      def initialize(table:)
        @table = table
      end

      def render?
        Mensa.config.placeholder
      end

      def columns
        table.display_columns
      end

      # Narrow cells where the rows have their checkbox and their actions
      def leading_cells
        (table.batch_actions? ? 1 : 0) + ((table.actions? && Mensa.config.row_actions_position == :front) ? 1 : 0)
      end

      def trailing_cells
        (table.actions? && Mensa.config.row_actions_position == :back) ? 1 : 0
      end

      def width(index)
        WIDTHS[index % WIDTHS.size]
      end
    end
  end
end
