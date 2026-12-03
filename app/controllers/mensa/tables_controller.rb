module Mensa
  class TablesController < ApplicationController
    include Mensa::TableFromRequest

    def show
      @table = table_from_request(params[:id])

      respond_to do |format|
        format.turbo_stream # Used for filtering
        format.html
      end
    end
  end
end
