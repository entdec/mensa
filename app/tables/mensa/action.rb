# frozen_string_literal: true

module Mensa
  # Provide additional links at the end of the row, with an icon, link and a name
  #
  # action :delete do
  #   link { |contact| delete_contact_path(contact) }
  #   link_attributes "data-turbo-method" => "delete"
  #   icon "fa-xmark"
  # end
  #
  # Or run a bit of code with the record, without a controller of your own:
  #
  # action :activate do
  #   process { |user| user.activate! }
  #   icon "fa-check"
  # end
  class Action
    include ConfigReaders

    defined_by Mensa::Config::ActionDsl

    attr_reader :name, :table

    def initialize(name, config:, table:)
      @name = name
      @table = table
      @config = config
    end

    def icon(record)
      if @config[:icon].is_a?(Proc)
        @config[:icon].call(record)
      else
        @config[:icon]
      end
    end

    config_reader :title
    config_reader :link, call: false
    config_reader :link_attributes
    config_reader :show, call: false
    config_reader :process, call: false

    def process?
      process.present?
    end

    # Stand in for a record's id and href in what's written once per table
    ID = "__mensa_record_id__"
    HREF = "__mensa_href__"

    # The path of Mensa's endpoint that runs it for a record. Made by the
    # routes once, as that's most of a link's time, each row's id filled in.
    def process_path(id, view_context)
      id = id.to_param.to_s
      # An id the routes would escape is left to them
      return table.path_with_params(view_context.mensa.table_row_action_path(table.name, name, id)) unless id.match?(/\A[\w-]+\z/)

      @process_path ||= table.path_with_params(view_context.mensa.table_row_action_path(table.name, name, ID))
      @process_path.sub(ID, id)
    end

    # The opening tag of its link to href. Its attributes are the same for
    # every row, so the tag's written once, each row's href filled in.
    def opening_tag(href, view_context)
      @opening_tag ||= begin
        attributes = link_attributes || {}
        attributes = {data: {turbo_method: :post}}.deep_merge(attributes) if process?
        view_context.link_to("", HREF, {class: "action", title: title}.deep_merge(attributes)).delete_suffix("</a>")
      end
      @opening_tag.sub(HREF) { ERB::Util.html_escape(href) }.html_safe
    end
  end
end
