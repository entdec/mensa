# frozen_string_literal: true

module Mensa
  module Tables
    # Runs a command (a key on the selected row) with its record, and renders
    # the table's rows again with the row it gives selected. Only records the
    # table shows, and only when the command's show allows it.
    class CommandsController < ::Mensa::ApplicationController
      include Mensa::TableFromRequest

      def create
        @table = table_from_request(params[:table_id])
        command = @table.commands.find { |c| c.name.to_s == params[:name].to_s }
        record = @table.context_scope.find_by(@table.model.primary_key => params[:record_id])
        return head :not_found unless command && record && command.show?(record)

        selected = command.perform(record, helpers)
        if selected.respond_to?(:id) && selected.persisted?
          response.headers["X-Mensa-Select"] = selected.id.to_s
          @table.select_id = selected.id
        end
        if command.edit?
          response.headers["X-Mensa-Edit"] = "true"
          @table.edit_selected = true
        end
        render "mensa/tables/rows/update", formats: :turbo_stream
      end
    end
  end
end
