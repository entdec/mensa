# frozen_string_literal: true

module Mensa
  # A param the table declares (`param :customer_id`), present in its params:
  # the context the page shows the table in, which narrows its rows.
  #
  #   param :customer_id, label: ->(id) { Customer.find(id).name }
  #   param :roles do |roles, params|
  #     where(role: roles)
  #   end
  class Param
    attr_reader :name, :value, :config, :table

    def initialize(name:, value:, config:, table:)
      @name = name.to_sym
      @value = value
      @config = config || {}
      @table = table
    end

    # The param's name for people, its model's attribute name when there is one
    def title
      model = table.model
      return model.human_attribute_name(name) if model.is_a?(Class) && model < ActiveRecord::Base

      name.to_s.humanize
    end

    # Its value for people: what label makes of it, else the value itself
    def label
      label = config[:label] ? table.instance_exec(value, &config[:label]) : value
      label.is_a?(Array) ? label.join(", ") : label.to_s
    end

    # The relation narrowed by its block (run on the relation, with the value
    # and the table's params), else where(name => value)
    def apply(relation)
      return relation.where(name => value) unless config[:block]

      relation.instance_exec(value, table.params, &config[:block])
    end
  end
end
