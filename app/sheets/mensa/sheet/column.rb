# frozen_string_literal: true

module Mensa
  module Sheet
    class Column
      attr_reader :key, :label, :type, :required, :readonly, :options, :extra, :frozen, :hint, :class_name

      def initialize(key:, label: nil, type: :text, required: false, readonly: false, options: nil, extra: false, frozen: false, hint: nil, class_name: nil)
        @key = key.to_s
        @label = label.presence&.to_s || @key.humanize
        @type = type.to_sym
        @required = required
        @readonly = readonly
        @options = normalize_options(options)
        @extra = extra
        @frozen = frozen ? true : false
        @hint = hint.presence&.to_s
        @class_name = class_name.presence&.to_s
      end

      def to_h
        {
          "key" => key,
          "label" => label,
          "type" => type.to_s,
          "required" => required,
          "readonly" => readonly,
          "extra" => extra,
          "frozen" => frozen,
          "hint" => hint,
          "className" => class_name,
          "options" => options&.map { |value, label| {"value" => value, "label" => label} }
        }.compact
      end

      private

      # Options are kept as [value, label] pairs, given as pairs, a hash of
      # value to label, hashes with value and label, or values (their own label).
      def normalize_options(options)
        return if options.nil?
        raise ArgumentError, "options must be pairs, a hash or hashes" unless options.respond_to?(:map)

        options.map do |option|
          case option
          when Array
            raise ArgumentError, "an option is a value and a label" unless option.size == 2
            option
          when Hash
            option = option.symbolize_keys
            raise ArgumentError, "an option has a value and a label" unless option.key?(:value) && option.key?(:label)
            [option[:value], option[:label]]
          else
            [option, option.to_s]
          end
        end
      end
    end
  end
end
