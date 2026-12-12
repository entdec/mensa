# frozen_string_literal: true

module Mensa
  module Sheet
    # A sheet as a form field: the element the browser builds the editor in,
    # its configuration, and the hidden input the form submits.
    class Component < ::Mensa::ApplicationComponent
      attr_reader :name, :height

      def initialize(columns:, form: nil, attribute: nil, name: nil, rows: [], extra_columns: false,
        extra_types: [:text], sortable: true, errors: {}, height: nil, label: nil, submit: :sheet, rows_url: nil, filter_errors: false)
        raise ArgumentError, "sheet needs a form and an attribute, or name:" if name.blank? && (form.nil? || attribute.blank?)
        # An extra choice column would have no options
        raise ArgumentError, "an extra column can't be a choice" if extra_types.map(&:to_sym).include?(:choice)

        raise ArgumentError, "submit is :sheet or :changes, not #{submit.inspect}" unless %i[sheet changes].include?(submit&.to_sym)

        # The rows come from the url, so they aren't also in the page
        raise ArgumentError, "rows_url: and rows: are both ways to give the rows, give one" if rows_url.present? && rows.present?
        # The rows' errors come with them from the url
        raise ArgumentError, "rows_url: gives the errors with the rows, errors: can't be given too" if rows_url.present? && errors.present?

        @submit = submit.to_sym
        @rows_url = rows_url.presence
        @columns = Mensa::Sheet.columns(columns)
        @rows = Array(rows)
        @extra_columns = extra_columns
        @extra_types = extra_types
        @sortable = sortable
        @errors = errors
        @filter_errors = filter_errors ? true : false
        @height = height
        @label = label || default_label(form, attribute)
        # With submit: :changes an edit is sent by the id of its row: a row without one couldn't be named
        if @submit == :changes && initial_rows.any? { |row| row["id"].blank? }
          raise ArgumentError, "with submit: :changes every row needs an id"
        end
        @name = name || "#{form.object_name}[#{attribute}]"
      end

      def config_json
        {
          columns: column_hashes,
          rows: initial_rows,
          rowsUrl: @rows_url,
          extraColumns: @extra_columns ? true : false,
          extraTypes: @extra_types.map(&:to_s),
          sortable: @sortable ? true : false,
          submit: @submit.to_s,
          errors: @errors,
          filterErrors: @filter_errors,
          label: @label,
          locale: I18n.locale.to_s,
          storageKey: "mensa:sheet:#{name}",
          i18n: I18n.t("mensa.sheet")
        }.to_json
      end

      # Empty until the rows are loaded: a sheet whose rows didn't load submits
      # nothing, which the server's parse refuses.
      def value_json
        return "" if @rows_url

        return {columns: column_hashes, changed: {}, added: [], removed: [], order: nil}.to_json if @submit == :changes

        {columns: column_hashes, rows: initial_rows}.to_json
      end

      def style
        "--mensa-sheet-height: #{height}" if height.present?
      end

      private

      def default_label(form, attribute)
        return if form.nil? || attribute.blank?

        model = form.object.class
        model.respond_to?(:human_attribute_name) ? model.human_attribute_name(attribute) : attribute.to_s.humanize
      end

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
