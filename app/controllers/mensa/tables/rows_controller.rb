# frozen_string_literal: true

module Mensa
  module Tables
    # Saves a value edited in a cell (an editable column) with the table's
    # update, and renders the table's rows again, as one change may change
    # others. Only records the table shows, and only cells that may be edited.
    class RowsController < ::Mensa::ApplicationController
      include Mensa::TableFromRequest

      def update
        @table = table_from_request(params[:table_id])
        column = @table.columns.find { |c| c.name.to_s == params[:column].to_s }
        record = @table.context_scope.find_by(@table.model.primary_key => params[:id])
        return head :not_found unless column && record && column.editable_for?(record)

        result = @table.update_cell(record, column, params[:value], helpers)
        if result == true
          response.headers["X-Mensa-Select"] = record.id.to_s
          @table.select_id = record.id
          render "mensa/tables/rows/update", formats: :turbo_stream
        else
          render json: {errors: result}, status: :unprocessable_content
        end
      end
    end
  end
end
