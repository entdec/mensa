# frozen_string_literal: true

module Mensa
  module Adapters
    # SQLite 3.25 or newer (window functions). LIKE and LOWER ignore the case
    # of ASCII letters only.
    class Sqlite < Base
    end
  end
end
