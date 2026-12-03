# frozen_string_literal: true

# Presents a single table-view, also in use when just one table is in view
module Mensa
  module View
    class Component < ::Mensa::ApplicationComponent
      include TablesHelper

      attr_reader :table

      def initialize(table)
        @table = table
      end

      # The table element's attributes: its controllers, for grouping, the
      # tree's folding and the keyboard (editing cells, commands)
      def table_attributes
        controllers = []
        data = {}
        if table.grouped?
          controllers << "mensa-groups"
          data[:mensa_groups_column_value] = table.group_column.name
        end
        controllers << "mensa-tree" if table.tree?
        if table.keyboard?
          controllers << "mensa-cells"
          data[:action] = "keydown->mensa-cells#keydown click->mensa-cells#click:capture dblclick->mensa-cells#doubleClick"
          data[:mensa_cells_rows_url_value] = table.path_with_params(helpers.mensa.table_path(table.name) + "/rows")
          data[:mensa_cells_commands_url_value] = table.path_with_params(helpers.mensa.table_path(table.name) + "/commands")
          data[:mensa_cells_commands_value] = table.commands.map { |command| {name: command.name, key: command.key} }.to_json
          data[:mensa_cells_texts_value] = {not_saved: I18n.t("mensa.editing.not_saved")}.to_json
        end
        data[:controller] = controllers.join(" ") if controllers.any?
        {data: data, tabindex: (table.keyboard? ? 0 : nil)}
      end

      # "orders", "users", etc. — used in the paging info line.
      def model_name_plural
        table.model.model_name.human(count: 2)
      end
    end
  end
end
