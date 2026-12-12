module Mensa
  class TableView < ApplicationRecord
    belongs_to :user, optional: true

    # JSON, also where the column is text (MariaDB)
    attribute :config, :json
  end
end
