# frozen_string_literal: true

module Mensa::Config
  # How a column's cells are edited:
  #
  #   column(:kind) do
  #     editable do
  #       as :select
  #       collection { [["Small", "small"], ["Large", "large"]] }
  #       show ->(record) { !record.locked? }
  #       value { |record| record.kind }
  #     end
  #   end
  class EditableDsl
    include DslLogic

    # The input: :text, :number, :date, :time or :select. By the column's
    # type when not given, :select with a collection
    option :as
    # The options of a select, [[label, value], …]
    option :collection
    # Whether the record's cell may be edited
    option :show, default: ->(record) { true }
    # The value put in the input, when it isn't the one shown
    option :value
  end
end
