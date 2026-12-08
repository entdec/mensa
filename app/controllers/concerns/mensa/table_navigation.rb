module Mensa
  # For a record's page to step to the previous and next record of the table it was opened from, in its order and with
  # its filters: the table's rows link to it with the table's state (Base#navigation_context) when its controller
  # includes this, which builds the table again from them.
  #
  #   class CustomersController < ApplicationController
  #     include Mensa::TableNavigation
  #
  #     def show
  #       table = traversed_mensa_table(:customers)
  #       @previous_customer, @next_customer = table.previous_record(@customer), table.next_record(@customer)
  #     end
  #   end
  module TableNavigation
    private

    def traversed_mensa_table(table_name)
      table = Mensa.for_name(table_name, traversed_mensa_table_config)
      table.request = request
      table.original_view_context = helpers
      table
    end

    def traversed_mensa_table_config
      filters_provided = params.key?(:filters)
      config = params.permit(:query, :table_view_id, order: {}, column_order: [], hidden_columns: [], params: {}, filters: {}).to_h
      config[:filters] = {} if filters_provided && !config.key?(:filters)
      config
    end

    def mensa_navigation_params
      traversed_mensa_table_config
    end
  end
end
