# frozen_string_literal: true

module Mensa
  # Represents a batch action that can be applied to multiple selected records.
  #
  # batch :archive do
  #   title "Archive"
  #   process { |records| records.update_all(archived: true) }
  # end
  class Format
    include ConfigReaders

    defined_by Mensa::Config::FormatDsl

    config_reader :format
    config_reader :time_zone
    config_reader :within, call: true
    alias_method :configured_within, :within

    def within = configured_within || 1.week

    # format :relative, "3 hours ago" in HTML
    def relative? = format.to_s == "relative"

    # The format for where a relative one won't do (a CSV): the time itself
    def absolute = relative? ? :long : format

    def initialize(config:, column:)
      @column = column
      @config = self.class.definition.merge(config || {})
    end
  end
end
