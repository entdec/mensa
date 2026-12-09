# frozen_string_literal: true

module Mensa
  module Sheet
    class Column
      attr_reader :key, :label, :type, :required, :readonly, :options, :extra

      def initialize(key:, label: nil, type: :text, required: false, readonly: false, options: nil, extra: false)
        @key = key.to_s
        @label = label.presence&.to_s || @key.humanize
        @type = type.to_sym
        @required = required
        @readonly = readonly
        @options = options
        @extra = extra
      end

      def to_h
        {
          "key" => key,
          "label" => label,
          "type" => type.to_s,
          "required" => required,
          "readonly" => readonly,
          "extra" => extra,
          "options" => options&.map { |value, label| {"value" => value, "label" => label} }
        }.compact
      end
    end
  end
end
