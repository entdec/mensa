# frozen_string_literal: true

module Mensa
  # A param the table declares (`param :customer_id`), present in its params:
  # the context the page shows the table in, which narrows its rows.
  #
  #   param :customer_id, label: ->(id) { Customer.find(id).name }
  #   param :screening_profile_id, title: "Profile"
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

    # The param's name for people: its title: (a proc runs in the table), else
    # its model's attribute name when there is one, else its name humanized
    def title
      title = config[:title]
      return table.instance_exec(&title) if title.respond_to?(:call)
      return title.to_s if title.present?

      model = table.model
      return model.human_attribute_name(name) if model.is_a?(Class) && model < ActiveRecord::Base

      name.to_s.humanize
    end

    # Its value for people: what label makes of it, else the value itself.
    # Worked out once, as label: may query.
    def label
      return @label if defined?(@label)

      label = config[:label] ? table.instance_exec(value, &config[:label]) : value
      @label = label.is_a?(Array) ? label.join(", ") : label.to_s
    end

    # Whether a value given for a param is there: false is, as is the "false"
    # the endpoints receive; nil, "" and an empty array or hash aren't
    def self.present?(value)
      return false if value.nil?
      return value.strip.present? if value.is_a?(String)
      return value.present? if value.is_a?(Array) || value.is_a?(Hash)

      true
    end

    # The relation narrowed by its block (run on the relation, with the value
    # and the table's params), else where(name => value)
    def apply(relation)
      return relation.where(name => value) unless config[:block]

      relation.instance_exec(value, table.params, &config[:block])
    end
  end
end
