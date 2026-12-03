# frozen_string_literal: true

module Mensa::Config
  class ColumnDsl
    include DslLogic

    # Defaults to whether the column has SQL, see Mensa::Column#sortable?
    option :sortable
    option :sanitize, default: true
    # Allows for sql-parts too
    #
    #   attribute 'EXTRACT(YEAR FROM AGE(born_on))::int as age'
    #
    option :attribute
    # Internal columns will never be shown, but are there to be selected, to be used in methods
    # Mensa doesn't select the whole records, to only select what we need
    option :internal, default: false
    option :method
    option :type
    option :format, default: :long, dsl_single_hash: Mensa::Config::FormatDsl, name_attribute: :format

    option :visible, default: true
    # Allows the user to group the table by this column (needs an SQL attribute)
    option :groupable, default: false
    # Aggregates the user can choose for this column in grouped tables,
    # any of :count, :sum, :min and :max
    option :aggregates, default: []
    option :render, dsl: Mensa::Config::RenderDsl
    option :filter, dsl: Mensa::Config::FilterDsl
    # Edited in its cell: `editable true`, or with a block, see EditableDsl.
    # The table's `update` saves it
    option :editable, dsl: Mensa::Config::EditableDsl

    #   aggregates :sum, :min, :max
    def aggregates(*functions)
      config[:aggregates] = functions.flatten.map(&:to_sym)
    end
  end
end
