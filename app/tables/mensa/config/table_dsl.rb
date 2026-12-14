# class UsersTable < Mensa::Base
#   model User
#
#   render do # default Standard components
#     html # Mensa::TableComponent::Default
#     json # Mensa::JsonRenderer::Default
#     csv # Mensa::CsvRenderer::Default
#   end
#
#   column(:first_name) do
#     filter
#     # render do
#     #   html do |c|
#     #     link_to(edit_contact_path(c)) do
#     #       content_tag("i", nil, class: "fal fa-book")
#     #     end
#     #   end
#     # end
#   end
#   column :last_name do
#     filter
#   end
#   column :email
#   column :phone_number
#   column :state
#   column :city
#   column :created_at
#
#   order last_name: :asc
#   link { |user| edit_user_path(user) }
#
#
#   action :activate do
#     link { |user| edit_user_path(user) }
#     icon "fa-check"
#   end
#   action :delete do
#     link { |user| edit_user_path(user) }
#     link_attributes "data-turbo-method" => "delete"
#     icon "fa-xmark"
#   end
# end

module Mensa::Config
  class TableDsl
    include DslLogic

    option :params, default: {}
    option :model, default: -> {
      begin
        self.class.name.demodulize.to_s.classify.gsub("Table", "").singularize.constantize
      rescue
        raise "No model found for #{self.class.name}"
      end
    }
    option :scope, default: -> { model.all }
    # Whether it has no rows when none of its declared params is present
    option :params_required, default: false

    # A param that's the context the table is shown in, see Mensa::Param:
    #
    #   param :customer_id, label: ->(id) { Customer.find(id).name }
    #   param :screening_profile_id, title: -> { t(".profile") }
    #   param :roles do |roles, params|
    #     where(role: roles)
    #   end
    #
    # Under context_params, as params has the values the table is given
    def param(name, title: nil, label: nil, &block)
      config[:context_params] ||= {}
      config[:context_params][name.to_sym] = {title:, label:, block:}
    end

    option :column, dsl_hash: Mensa::Config::ColumnDsl
    alias_method :column_with_its_own_format, :column

    # A column without a format of its own gets its name's from
    # Mensa.config.column_formats ({updated_at: :relative})
    def column(name = nil, &block)
      default = name && Mensa.config.column_formats[name.to_sym]
      return column_with_its_own_format(name, &block) unless default

      column_with_its_own_format(name) do
        config[:format] = config[:format].merge(format: default)
        instance_eval(&block) if block
      end
    end
    option :link

    option :exportable, default: true

    # Whether its rows are counted for its pages, `count false` pages without:
    # no total, a next page while there are more rows (Mensa.config.slow_count
    # says in the log which tables are slow to count)
    option :count, default: true
    option :export_with_password, default: false

    # Default sort order {column: direction, column: direction}
    option :order, default: {}

    # Order of columns in the table
    option :column_order

    # Group rows by this column, e.g. `group_by :status`
    option :group_by
    # Aggregates shown per group, e.g. `aggregates market_cap: :sum`
    option :aggregates

    # Show the rows as a tree of their parent column, depth first, siblings by
    # their position column (by primary key without one):
    #
    #   tree parent: :parent_id, position: :position
    option :tree
    # Rows on a page of a tree, made of whole top-level subtrees
    option :tree_page_size, default: 200

    # Actions
    option :action, dsl_hash: Mensa::Config::ActionDsl

    # Saves a value edited in a cell of an editable column, called with the
    # record, the column's name and the value; returns true, or the errors
    # (a string or an array of them)
    #
    #   update { |category, column, value| category.update(column => value) || category.errors.full_messages }
    option :update

    # Something done to the selected row with a key, see Mensa::Command
    option :command, dsl_hash: Mensa::Config::CommandDsl

    option :batch, dsl_hash: Mensa::Config::BatchDsl

    option :render, dsl: Mensa::Config::RenderDsl

    option :supports_custom_views, default: true
    option :show_header, default: true
    # Whether the table allows to change column ordering
    option :view_columns_ordering, default: true

    option :view, dsl_hash: Mensa::Config::ViewDsl

    # Reusable part of a view, which views apply with `include :name`:
    #
    #   partial :open do
    #     filter :state do
    #       operator :isnt
    #       value ["completed", "cancelled"]
    #     end
    #   end
    def partial(name, &block)
      partials[name.to_sym] = block
    end

    def view(name = nil, &block)
      config[:views] ||= {}
      config[:views][name] = Mensa::Config::ViewDsl.new(nil, partials: partials, &block).config
    end

    # Syntactic sugar for `column :carrier_id do internal true end`.
    def internal(name, &block)
      column(name) do
        internal true
        filter false
        instance_exec(&block) if block
      end
    end

    private

    def partials
      @partials ||= {}
    end
  end
end
