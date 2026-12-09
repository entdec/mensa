# frozen_string_literal: true

module Mensa
  # A sheet's JSON read back on the server: its columns checked against the
  # declared ones, its rows kept as given.
  module Sheet
    TYPES = %i[text long_text number date choice boolean].freeze

    class Invalid < StandardError; end

    Data = ::Data.define(:columns, :rows)

    # An extra column's key, as the browser makes it from its label.
    EXTRA_KEY = /\A[a-z0-9][a-z0-9_]*\z/

    # Columns from hashes (or columns, kept as they are).
    def self.columns(definitions)
      definitions.map { |definition| definition.is_a?(Column) ? definition : Column.new(**definition.to_h.symbolize_keys) }
    end

    # Known columns are checked by key and type, their label is the declared
    # one. Extra columns are only allowed with `extra_columns`, of `extra_types`;
    # a declared column with `extra: true` is one too (it may be renamed,
    # retyped or gone), so the columns parse returned can be given back.
    # Values aren't checked: that's the app's.
    def self.parse(json, columns:, extra_columns: false, extra_types: [:text])
      document = json.is_a?(String) ? JSON.parse(json) : json
      raise Invalid, "a sheet is an object with columns and rows" unless document.is_a?(Hash)

      declared = Sheet.columns(columns).reject(&:extra).index_by(&:key)
      extra_types = extra_types.map(&:to_sym)
      parsed = Array(document["columns"]).map do |column|
        raise Invalid, "a column is an object" unless column.is_a?(Hash)

        parse_column(column, declared, extra_columns, extra_types)
      end

      keys = parsed.map(&:key)
      raise Invalid, "duplicate column #{(keys - keys.uniq).first}" if keys.uniq.size != keys.size
      missing = declared.keys - keys
      raise Invalid, "missing column #{missing.first}" if missing.any?

      Data.new(columns: parsed, rows: Array(document["rows"]).map { |row| parse_row(row, keys) })
    rescue JSON::ParserError => e
      raise Invalid, e.message
    end

    def self.parse_column(column, declared, extra_columns, extra_types)
      key = column["key"].to_s
      type = column["type"].to_s.to_sym
      known = declared[key]

      if known
        raise Invalid, "column #{key} is #{known.type}, not #{type}" if known.type != type
        known
      else
        raise Invalid, "unknown column #{key}" unless extra_columns
        raise Invalid, "a column needs a key other than id" if key.blank? || key == "id"
        raise Invalid, "column key #{key} isn't lower case letters, digits and underscores" unless key.match?(EXTRA_KEY)
        raise Invalid, "column #{key} can't be of type #{type}" unless extra_types.include?(type)
        Column.new(key: key, label: column["label"], type: type, extra: true)
      end
    end

    def self.parse_row(row, keys)
      raise Invalid, "a row is an object" unless row.is_a?(Hash)
      raise Invalid, "a row without an id" if row["id"].blank?

      unknown = row.keys - keys - ["id"]
      raise Invalid, "no column #{unknown.first}" if unknown.any?

      {"id" => row["id"]}.merge(row.except("id"))
    end

    private_class_method :parse_column, :parse_row
  end
end
