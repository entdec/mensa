# frozen_string_literal: true

module Mensa
  # Builds a table as the browser shows it, from what a request sends: its
  # view, filters, search, order, page, columns and the table's params. For
  # the table's own page and for endpoints that render it again.
  module TableFromRequest
    extend ActiveSupport::Concern

    private

    def table_from_request(name)
      filters_provided = params.key?(:filters)
      config = params.permit(:format, :query, :id, :page, :table_view_id, :turbo_frame_id, :group_by, order: {}, column_order: [], hidden_columns: [], params: {}, filters: {}, aggregates: {}).to_h
      config.delete("id")
      config[:filters] = {} if filters_provided && !config.key?(:filters)
      # aggregates= (blank) means none, also when the view has some
      config[:aggregates] = {} if params.key?(:aggregates) && !config.key?(:aggregates)

      view_lookup_table = Mensa.for_name(name, config)
      @view = if params[:table_view_id].present?
        Mensa::TableView.find_by(table_name: name, id: params[:table_view_id]) ||
          view_lookup_table.system_views.find { |v| v.id == params[:table_view_id].to_sym }
      else
        view_lookup_table.default_system_view
      end

      config = (@view&.config&.deep_transform_keys(&:to_sym) || {}).merge(config.deep_symbolize_keys)

      table = Mensa.for_name(name, config)
      table.request = request
      table.table_view = @view
      table.original_view_context = helpers
      table
    end
  end
end
