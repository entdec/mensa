module Mensa
  class Base
    include Pagy::Method
    include ConfigReaders

    defined_by Mensa::Config::TableDsl
    include Scope

    attr_writer :original_view_context
    attr_accessor :component, :name, :table_view, :request
    # The row to select when the rows are rendered again (after an edit or a
    # command), and whether to start editing it
    attr_accessor :select_id, :edit_selected

    config_reader :params
    # Blocks, as their defaults are: asked for many times a request, worked
    # out once
    config_reader :model, memoize: true
    config_reader :scope, memoize: true
    config_reader :link, call: false
    config_reader :supports_custom_views?
    config_reader :view_columns_ordering?
    config_reader :show_header?
    config_reader :exportable?
    config_reader :export_with_password?

    def initialize(config = {})
      normalized_config = config.to_h.deep_symbolize_keys
      @config = self.class.definition.merge(normalized_config)
      @params = (@config[:params].presence || {}).deep_symbolize_keys
      # The page's starting filters travel inside the params, see start_filters
      start_filters = @params.delete(Mensa::TableParams::FILTERS_KEY.to_sym)
      @start_filters = start_filters.is_a?(Hash) ? start_filters : {}
      @config[:params] = @params

      # Hidden columns can come from browser state saved for different params,
      # so skip names that aren't columns of this table. With the column
      # customizer's state (it sends the order along with what's hidden), that
      # state decides every column, so one hidden by default can be shown.
      hidden = Array(current_hidden_columns).map(&:to_sym)
      if normalized_config.key?(:column_order)
        columns.reject(&:internal?).each { |c| c.config[:visible] = !hidden.include?(c.name) }
      else
        hidden.each do |column_name|
          c = columns.find { |c| c.name == column_name }
          c.config[:visible] = false if c
        end
      end
    end

    # The filters the page starts it with (`table :orders, filters: {…}`),
    # {column => {value:, operator:}}: the default view's filters, so they can
    # be removed and reset returns to them. They travel to the endpoints
    # inside its params, under Mensa::TableParams::FILTERS_KEY.
    attr_reader :start_filters

    # Its params as they're sent to its endpoints: with its starting filters
    def endpoint_params
      start_filters.present? ? params.merge(Mensa::TableParams::FILTERS_KEY.to_sym => start_filters) : params
    end

    # Its declared params (`param`) that are present, in the order declared
    def context_params
      @context_params ||= (config[:context_params] || {}).filter_map do |param_name, param_config|
        next unless Mensa::Param.present?(params[param_name])

        Mensa::Param.new(name: param_name, value: params[param_name], config: param_config, table: self)
      end
    end

    # The scope narrowed by its context params, what everything the table
    # shows or reaches is built on; none (an empty array for a scope that
    # isn't a relation) with `params_required` and none of its declared params
    # present. Calls scope, which a table can override.
    def context_scope
      @context_scope ||= if config[:params_required] && context_params.empty?
        relation = scope
        relation.respond_to?(:none) ? relation.none : []
      else
        context_params.inject(scope) { |relation, param| param.apply(relation) }
      end
    end

    # The table's name for people, in a sentence: its model's, in the plural
    # ("automations" for agito_automations), else its own name humanized
    def human_name
      return name.to_s.humanize.downcase unless model.respond_to?(:model_name)

      name = model.model_name
      # Without a translation human gives the singular, whatever the count
      translated = model.respond_to?(:i18n_scope) && I18n.exists?("#{model.i18n_scope}.models.#{name.i18n_key}")
      (translated ? name.human(count: 2) : name.human.pluralize).downcase_first
    end

    def column_order
      order = config[:column_order].presence || config[:columns]&.keys
      order = order&.map(&:to_sym)
      return order if order.nil?

      all_keys = (config[:columns]&.keys || []).map(&:to_sym)
      return order if all_keys.empty?

      # A column_order can come from browser state or a view saved for
      # different params, or before columns were added, so drop names that
      # aren't columns here and append the columns it doesn't list. Internal
      # columns are never in it, as the column customizer doesn't show them.
      # Appending keeps every column in columns and selected_scope, so no
      # column disappears and their filters and attributes keep working.
      (order & all_keys) | all_keys
    end

    # Returns all columns
    def columns
      ensure_internal_columns_for_joined_associations
      @columns ||= column_order.map { |column_name| Mensa::Column.new(column_name, config: config.dig(:columns, column_name), table: self) }
    end

    # Returns a column by name
    # @param [String] name
    def column(name)
      found_column = columns.find { |c| c.name == name.to_sym }
      return found_column if found_column || @internal_columns_ensured

      @columns = nil
      columns.find { |c| c.name == name.to_sym }
    end

    # Returns the columns to be displayed, ordered by column_order.
    def display_columns
      @display_columns ||= begin
        order = column_order || []
        columns
          .select(&:visible?)
          .reject(&:internal?)
          .sort_by { |col| order.index(col.name) || Float::INFINITY }
      end
    end

    # Returns the rows to be displayed
    def rows
      @rows ||= paged_scope.map { |row| Mensa::Row.new(self, row) }
    end

    def export_rows
      ordered_scope.map { |row| Mensa::Row.new(self, row) }
    end

    def system_views
      @system_views ||= begin
        default_config = {name: I18n.t("mensa.views.default")}
        views = config[:views]&.key?(:default) ? [] : [Mensa::SystemView.new(:default, config: with_start_filters(default_config), table: self)]
        views + (config[:views] || {}).keys.map do |view_name|
          view_config = config.dig(:views, view_name) || {}
          view_config = with_start_filters(default_config.merge(view_config.compact)) if view_name == :default
          Mensa::SystemView.new(view_name, config: view_config, table: self)
        end
      end
    end

    def default_system_view
      system_views.find { |view| view.id == :default }
    end

    # Returns true if the table has filters
    def filters?
      columns.any?(&:filter?)
    end

    def active_filters
      filters_for(config[:filters])
    end

    # True when the filters differ from the selected view's, so there is
    # something to save or reset
    def filters_customized?
      view_filters = (table_view&.config || {}).deep_symbolize_keys[:filters]
      comparable_filters(active_filters) != comparable_filters(filters_for(view_filters))
    end

    def actions?
      config[:actions].present?
    end

    # The block saving a value edited in a cell (`update`)
    def update_block
      config[:update]
    end

    # Saves the value edited in the column's cell of the record: true, or the
    # errors as an array
    def update_cell(record, column, value, view_context = nil)
      args = [record, column.name, value]
      result = view_context ? view_context.instance_exec(*args, &update_block) : update_block.call(*args)
      return true if result == true

      errors = Array(result).flatten.compact_blank.map(&:to_s)
      errors.presence || [I18n.t("mensa.editing.not_saved")]
    end

    def editable?
      display_columns.any?(&:editable?)
    end

    def commands
      @commands ||= (config[:commands] || {}).map { |name, command_config| Mensa::Command.new(name, config: command_config, table: self) }
    end

    def commands?
      commands.any?
    end

    # Whether it has a selected cell, moved with the keyboard: with editable
    # cells or commands
    def keyboard?
      editable? || commands?
    end

    def actions
      return @actions if @actions

      @actions ||= config[:actions].keys.map { |action_name| Mensa::Action.new(action_name, config: config.dig(:actions, action_name), table: self) }
    end

    # True when the table has batch actions the user may run
    def batch_actions?
      visible_batch_actions.present?
    end

    def batch_actions
      return @batch_actions if @batch_actions

      @batch_actions ||= (config[:batches] || {}).keys.map { |batch_name| Mensa::BatchAction.new(batch_name, config: config.dig(:batches, batch_name), table: self) }
    end

    # The batch actions whose show allows them, remembered once there's a view
    # context to check them in
    def visible_batch_actions
      return @visible_batch_actions if @visible_batch_actions

      view_context = @original_view_context || component&.original_view_context
      visible = batch_actions.select { |batch_action| batch_action.show?(view_context) }
      view_context ? (@visible_batch_actions = visible) : visible
    end

    # Returns the current path with configuration
    def path(order: {}, turbo_frame_id: current_turbo_frame_id, table_view_id: current_table_view_id, page: current_page, column_order: current_column_order, hidden_columns: current_hidden_columns, user_params: nil)
      # FIXME: if someone doesn't use as: :mensa in the routes, it breaks
      path = original_view_context.mensa.table_path(name)
      query = {
        params: user_params || endpoint_params,
        filters: filters_param,
        query: current_query,
        order: order_hash(order),
        turbo_frame_id: turbo_frame_id,
        table_view_id: table_view_id,
        page: page,
        column_order: column_order,
        hidden_columns: hidden_columns,
        group_by: group_by_param,
        aggregates: aggregates_param
      }.compact.to_query

      query.present? ? "#{path}?#{query}" : path
    end

    # Appends this table's params to a Mensa endpoint path, so the endpoint
    # can rebuild the table (see Mensa::TableParams).
    def path_with_params(path)
      Mensa::TableParams.append_to(path, endpoint_params)
    end

    # Key under which the browser persists this table's layout (column order
    # and hidden columns), per controller, action and table: shared by the
    # table on every record.
    def storage_key
      context = original_view_context if @original_view_context || component
      if context.respond_to?(:controller_name) && context.respond_to?(:action_name)
        "#{context.controller_name}_#{context.action_name}_#{name}"
      else
        name.to_s
      end
    end

    # Key under which the browser persists the rest of its state (page,
    # filters, search, order, view, grouping, folds, ...): per table and
    # params and starting filters (its endpoint_params), so one record's state
    # isn't replayed on another's, also when the page passes the record as a
    # starting filter. Without either it's storage_key.
    def state_storage_key
      digest = Mensa::TableParams.digest(endpoint_params)
      digest ? "#{storage_key}-#{digest}" : storage_key
    end

    def all_views
      @all_views ||= system_views + TableView.where(table_name: name).where(user: [nil, current_user]).to_a
    end

    def views?
      all_views.reject { it.id == :default }.present?
    end

    # The user that owns custom views. Returns nil when the host application has
    # no current user, in which case views cannot be saved.
    def current_user
      return Current.user if defined?(Current) && Current.respond_to?(:user)

      nil
    end

    def table_id
      return @table_id if @table_id

      @table_id = current_turbo_frame_id || "#{name.to_s.gsub("/", "__")}-#{SecureRandom.base36}"
    end

    def original_view_context
      @original_view_context || component.original_view_context
    end

    def current_query
      config[:query]
    end

    def current_order
      config[:order]
    end

    def current_order_provided?
      config.key?(:order)
    end

    def current_table_view_id
      config[:table_view_id]
    end

    def current_page
      config[:page]
    end

    def current_column_order
      config[:column_order]
    end

    def current_hidden_columns
      config[:hidden_columns]
    end

    def current_turbo_frame_id
      config[:turbo_frame_id]
    end

    # Whether its rows are counted for its pages (`count false` doesn't)
    def counted?
      config[:count] != false
    end

    # The SQL that differs between databases, for the database of its model
    def adapter
      @adapter ||= Mensa::Adapters.for(model.respond_to?(:connection) ? model.connection : nil)
    end

    # Whether its rows' links carry its state (navigation_context): only when the page they lead to has a controller
    # that includes Mensa::TableNavigation, which reads it; other links stay short. Decided once, by the first row's
    # link, as a table's rows lead to the same kind of page
    def navigation_for?(url)
      return @navigation_for if defined?(@navigation_for)

      @navigation_for = Mensa.table_navigation?(url)
    end

    # navigation_context as a query string, the same for every row
    def navigation_query
      @navigation_query ||= navigation_context.deep_stringify_keys.to_query
    end

    # Minimal state needed to reconstruct this table on another page (for
    # next_record/previous_record navigation).
    def navigation_context
      context = {}

      context[:params] = endpoint_params if endpoint_params.present?
      context[:query] = current_query if config.key?(:query) && !current_query.nil?
      context[:order] = current_order if current_order.present?
      context[:filters] = config[:filters] if config[:filters].present?
      context[:table_view_id] = current_table_view_id if config.key?(:table_view_id) && !current_table_view_id.nil?
      context[:column_order] = current_column_order if config.key?(:column_order) && !current_column_order.nil?
      context[:hidden_columns] = current_hidden_columns if config.key?(:hidden_columns) && !current_hidden_columns.nil?
      context[:group_by] = current_group_by if grouped?

      context
    end

    # Grouping in a URL, blank means "explicitly not grouped" so it overrides
    # the view's default
    def group_by_param
      current_group_by.to_s unless config[:group_by].nil?
    end

    def aggregates_param
      current_aggregates.presence || ("" unless config[:aggregates].nil?)
    end

    # Blank means "explicitly no filters", which overrides the view's default
    def filters_param
      return unless config.key?(:filters)

      config[:filters].presence || ""
    end

    private

    # The default view's config with the starting filters added to its own
    def with_start_filters(view_config)
      return view_config if start_filters.empty?

      view_config.merge(filters: (view_config[:filters] || {}).merge(start_filters))
    end

    def filters_for(filters)
      (filters || {}).filter_map do |column_name, filter_config|
        col = column(column_name)
        # Columns without SQL can only be filtered with a custom scope, skip
        # filters on them, e.g. from browser state saved earlier
        next if col.nil? || !(col.sql? || col.filter?)

        definition = config.dig(:columns, col.name, :filter)
        definition = {} unless definition.is_a?(Hash)
        requested = (filter_config || {}).to_h.symbolize_keys.slice(:value, :operator)
        Mensa::Filter.new(column: col, config: definition.merge(requested), table: self)
      end
    end

    # Operator and value per column, the value only when the operator takes one
    def comparable_filters(filters)
      filters.to_h do |filter|
        value = filter.comparable_value if filter.operator_with_value?
        [filter.column.name, [filter.operator, value]]
      end
    end

    def ensure_internal_columns_for_joined_associations
      return if @internal_columns_ensured

      config[:columns] ||= {}

      auto_internal_column_names.each do |column_name|
        config[:columns][column_name] ||= {internal: true, filter: false}
      end

      @internal_columns_ensured = true
    end

    def auto_internal_column_names
      joined_association_names.filter_map do |association_name|
        reflection = model.reflect_on_association(association_name)
        reflection&.foreign_key&.to_sym
      end.uniq
    end

    def joined_association_names
      relation = context_scope
      return [] unless relation.respond_to?(:joins_values) && relation.respond_to?(:left_outer_joins_values)

      (relation.joins_values + relation.left_outer_joins_values).flat_map do |join_value|
        association_names_from_join_value(join_value)
      end.compact.uniq
    end

    def association_names_from_join_value(join_value)
      case join_value
      when Symbol, String
        [join_value.to_sym]
      when Array
        join_value.flat_map { |value| association_names_from_join_value(value) }
      when Hash
        join_value.flat_map do |association_name, nested_join_values|
          [association_name.to_sym, *association_names_from_join_value(nested_join_values)]
        end
      else
        []
      end
    end
  end
end
