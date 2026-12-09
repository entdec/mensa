# frozen_string_literal: true

module Mensa
  module Sheet
    # A sheet as a form field: the element the browser builds the editor in,
    # its configuration, and the hidden input the form submits.
    class Component < ::Mensa::ApplicationComponent
      attr_reader :name, :height

      def initialize(columns:, form: nil, attribute: nil, name: nil, rows: [], extra_columns: false,
        extra_types: [:text], sortable: true, errors: {}, height: nil, label: nil)
        raise ArgumentError, "sheet needs a form and an attribute, or name:" if name.blank? && (form.nil? || attribute.blank?)

        @columns = Mensa::Sheet.columns(columns)
        @rows = rows
        @extra_columns = extra_columns
        @extra_types = extra_types
        @sortable = sortable
        @errors = errors
        @height = height
        @label = label
        @name = name || "#{form.object_name}[#{attribute}]"
      end

      def config_json
        {
          columns: column_hashes,
          rows: initial_rows,
          extraColumns: @extra_columns ? true : false,
          extraTypes: @extra_types.map(&:to_s),
          sortable: @sortable ? true : false,
          errors: @errors,
          label: @label,
          locale: I18n.locale.to_s,
          storageKey: "mensa:sheet:#{name}",
          i18n: I18n.t("mensa.sheet")
        }.to_json
      end

      def value_json
        {columns: column_hashes, rows: initial_rows}.to_json
      end

      def style
        "--mensa-sheet-height: #{height}" if height.present?
      end

      private

      def column_hashes
        @column_hashes ||= @columns.map(&:to_h)
      end

      # Row ids are strings in the browser, a row without one gets it there.
      def initial_rows
        @initial_rows ||= @rows.map do |row|
          row = row.to_h.stringify_keys
          row["id"].blank? ? row.except("id") : {"id" => row["id"].to_s}.merge(row.except("id"))
        end
      end
    end
  end
end
