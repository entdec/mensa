# frozen_string_literal: true

module Mensa
  # Something done to the selected row with a key, in a table with a selected
  # cell (see Keyboard commands in the README):
  #
  #   command :indent do
  #     key "Tab"
  #     show ->(category) { category.position.positive? }
  #     process { |category| category.indent! }
  #   end
  #
  #   command :add_below do
  #     key "Enter"
  #     edit true
  #     process { |category| category.siblings.create!(position: category.position + 1) }
  #   end
  #
  # Mensa POSTs to its own endpoint, which finds the record through the
  # table's scope and only runs the command when `show` allows it.
  class Command
    include ConfigReaders

    defined_by Mensa::Config::CommandDsl

    attr_reader :name, :table

    def initialize(name, config:, table:)
      @name = name
      @table = table
      @config = self.class.definition.merge(config || {})
    end

    config_reader :key
    config_reader :title
    config_reader :show, call: false
    config_reader :process, call: false
    config_reader :edit?

    def show?(record) = (show.nil? || evaluate(show, record)) ? true : false

    # Runs it with the record, in the view context when there is one, so route
    # helpers work; the record to select afterwards
    def perform(record, view_context = nil)
      result = evaluate(process, record, view_context)
      result.is_a?(ActiveRecord::Base) ? result : record
    end

    private

    def evaluate(block, record, view_context = nil)
      return block.call(record) unless view_context

      view_context.instance_exec(record, &block)
    end
  end
end
