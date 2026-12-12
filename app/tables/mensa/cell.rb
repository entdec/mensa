# frozen_string_literal: true

module Mensa
  class Cell
    include ActionView::Helpers::SanitizeHelper
    include ::ApplicationHelper
    include ActionView::Helpers::TagHelper
    include ActionView::Helpers::DateHelper
    include ActionView::Helpers::UrlHelper
    include Rails.application.routes.url_helpers

    # What the sanitizer changes in text: tags and entities, a carriage
    # return or a NUL (the HTML parser's own) and a non-breaking space
    # (written as &nbsp;). Other text comes out as it went in.
    MARKUP = /[<>&\r\0\u00a0]/

    attr_reader :column, :row

    # Pass a value to format one that doesn't come from a row, e.g. a group's
    def initialize(row:, column:, value: nil)
      @row = row
      @column = column
      @value = value
      @value_given = row.nil?
    end

    def value
      return @value if @value_given

      @value_given = true
      @value = row.value(column)
    end

    # The value in the given format, without custom render blocks or a <td>
    def formatted(format = :html)
      send(:"to_#{format}")
    end

    # Renders the cell's content in the given format. The :html format
    # includes the surrounding <td>; when a custom html render block returns
    # its own td (e.g. content_tag(:td, ..., class: ...)), that one is used.
    def render(format)
      content = render_content(format)
      return content unless format.to_sym == :html

      attributes = td_attributes
      prefix = tree_prefix
      return content_tag(:td, safe_join([prefix, content].compact), **attributes) unless td?(content)
      return content if attributes.empty? && prefix.nil?

      merge_into_td(content, attributes, prefix)
    end

    # The td's attributes: its column, and for a cell that may be edited how
    def td_attributes
      return {} unless row

      attributes = {}
      attributes[:data] = {mensa_column: column.name} if row.table.keyboard?
      if column.editable_for?(row.record)
        attributes[:class] = "mensa-table__cell--editable"
        attributes[:data].merge!(
          mensa_editable: true,
          mensa_edit_as: column.edit_as,
          mensa_edit_value: column.edit_value(row.record, value)
        )
        attributes[:data][:mensa_edit_collection] = column.edit_collection_json if column.edit_as == :select
      end
      attributes
    end

    # In a tree's first column: indented by its depth, with a button to fold
    # its children
    def tree_prefix
      return unless row&.table&.tree? && row.table.display_columns.first == column

      toggle = if row.children?
        content_tag(:button, content_tag(:i, "", class: Mensa.config.icons[:tree_toggle] || "fa-solid fa-chevron-down"),
          type: "button", class: "mensa-tree__toggle", aria: {expanded: true, label: I18n.t("mensa.tree.toggle")},
          data: {action: "click->mensa-tree#toggle"})
      else
        content_tag(:span, "", class: "mensa-tree__leaf")
      end
      content_tag(:span, toggle, class: "mensa-tree__indent", style: "--mensa-tree-depth: #{row.depth}")
    end

    private

    # Only HTML-safe output counts, so plain strings are still escaped.
    def td?(content)
      content.html_safe? && content.to_s.lstrip.match?(/\A<td[\s>]/i)
    end

    # A render block's own td, with the cell's attributes and prefix added
    def merge_into_td(content, attributes, prefix)
      fragment = Nokogiri::HTML::DocumentFragment.parse(content.to_s)
      td = fragment.at_css("td")
      return content unless td

      attributes.fetch(:data, {}).each { |key, val| td["data-#{key.to_s.dasherize}"] = val.to_s }
      td["class"] = [td["class"], attributes[:class]].compact.join(" ") if attributes[:class]
      td.prepend_child(Nokogiri::HTML::DocumentFragment.parse(prefix.to_s)) if prefix
      fragment.to_html.html_safe
    end

    def render_content(format)
      proc = column.config.dig(:render, format.to_sym)
      if proc
        row.table.original_view_context.instance_exec(row.record, &proc)
      else
        send(:"to_#{format}")
      end
    end

    def to_html
      case value
      when NilClass
        ""
      when TrueClass
        content_tag(:i, "", class: Mensa.config.icons[:cell_true] || "fa-solid fa-check")
      when FalseClass
        content_tag(:i, "", class: Mensa.config.icons[:cell_false] || "fa-solid fa-xmark")
      when Array
        value.to_fs(:db)
      when Date, Time, DateTime
        if column.format.relative?
          relative_time(value)
        else
          I18n.l(value.in_time_zone(column.format.time_zone), format: column.format.format)
        end
      else
        text = value.to_s
        # Text without markup comes out of the sanitizer as it went in, and
        # that parses every cell as HTML
        (column.sanitize? && (!text.valid_encoding? || text.match?(MARKUP))) ? sanitize(text) : text.html_safe
      end
    end

    def to_csv
      case value
      when NilClass
        ""
      when TrueClass, FalseClass
        value.to_s
      when Date
        I18n.l(value.in_time_zone(column.format.time_zone), format: column.format.absolute)
      when Time, DateTime
        value.in_time_zone(column.format.time_zone).to_fs(column.format.absolute)
      else
        strip_tags(value.to_s)
      end
    end

    # format :relative: "3 hours ago", "in 2 days", "yesterday" for a date, within the format's within; further off
    # its date ("5 Dec", with the year when it isn't this one). The time itself in a <time>, and in its title
    def relative_time(value)
      time = value.in_time_zone(column.format.time_zone)
      text = value.is_a?(Date) ? relative_date_text(value) : relative_time_text(time)
      text ||= I18n.l(time.to_date, format: I18n.t((time.year == Time.current.year) ? "mensa.relative.date" : "mensa.relative.date_with_year"))
      content_tag(:time, text, datetime: value.is_a?(Date) ? value.iso8601 : time.iso8601,
        title: I18n.l(value.is_a?(Date) ? value : time, format: :long))
    end

    def relative_time_text(time)
      return if (Time.current - time).abs > column.format.within

      key = (time > Time.current) ? "mensa.relative.from_now" : "mensa.relative.ago"
      I18n.t(key, time: time_ago_in_words(time))
    end

    def relative_date_text(date)
      days = (Date.current - date).to_i
      return if days.abs.days > column.format.within

      case days
      when 0 then I18n.t("mensa.relative.today")
      when 1 then I18n.t("mensa.relative.yesterday")
      when -1 then I18n.t("mensa.relative.tomorrow")
      else I18n.t((days > 0) ? "mensa.relative.days_ago" : "mensa.relative.days_from_now", count: days.abs)
      end
    end
  end
end
