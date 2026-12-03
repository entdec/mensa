# frozen_string_literal: true

module Mensa::Config
  # A key that does something to the selected row, see Mensa::Command
  class CommandDsl
    include DslLogic

    # The key, as "Tab", "Shift+Tab", "Alt+Shift+ArrowUp", "Ctrl+Enter", "Delete"
    option :key
    option :title, default: -> { name.to_s.humanize }
    # Whether it may be done to the record
    option :show, default: ->(record) { true }
    # Does it, with the record. May return the record to select afterwards
    # (e.g. one it made)
    option :process
    # Start editing the selected row's first editable cell afterwards
    option :edit, default: false
  end
end
