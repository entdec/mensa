# frozen_string_literal: true

module Mensa
  # scope -> filtered_scope -> ordered_scope -> selected_scope ->
  module Scope
    extend ActiveSupport::Concern
    include Search
    include Grouping
    include Tree

    included do
    end

    # Returns the scope, but filtered
    def filtered_scope
      return @filtered_scope if @filtered_scope

      @filtered_scope = context_scope
      @filtered_scope = search(@filtered_scope, current_query) if current_query.present?

      # Use inject
      active_filters.each do |filter|
        @filtered_scope = filter.filter_scope(@filtered_scope)
      end

      @filtered_scope
    end

    # Returns the filtered_columns, but ordered, we always reorder, scope shouldn't include ordering
    def ordered_scope
      return @ordered_scope if @ordered_scope

      # A tree's rows are its scope's, matching or above what matches
      return @ordered_scope = tree_ordered_scope if tree?

      # Builds the search order clause too, so do this first
      relation = filtered_scope

      # Grouped rows are sorted by the group first, so groups stay together
      clauses = []
      clauses << group_order_clause if grouped?
      clauses << effective_order(except: group_column&.name)
      clauses << search_order_clause if clauses.last.blank?
      clause = clauses.compact_blank.join(", ")

      @ordered_scope = relation.reorder(clause.presence && Arel.sql(clause))
    end

    # Return the ordered_scope, but with only the columns selected
    def selected_scope
      return @selected_scope if @selected_scope

      ensure_internal_columns_for_joined_associations

      @selected_scope = ordered_scope
      @selected_scope = @selected_scope.select((id_column? ? [:id] : []) + columns.filter_map(&:attribute))
      @selected_scope = @selected_scope.select(group_select) if grouped?
      @selected_scope = @selected_scope.select(*tree_selects) if tree?

      @selected_scope
    end

    def paged_scope
      return tree_paged_scope if tree?

      pagy_object
      @records
    end

    def pagy_details
      return tree_paging if tree?

      pagy_object
      @pagy_details
    end

    # Returns the next record in the fully filtered/ordered result set.
    # Pagination is intentionally ignored. One query asks for the record's
    # neighbours (LAG and LEAD over the table's order), rather than loading
    # every row, and next_record and previous_record share it.
    def next_record(record)
      adjacent_record(record, step: 1)
    end

    # Returns the previous record in the fully filtered/ordered result set.
    # Pagination is intentionally ignored.
    def previous_record(record)
      adjacent_record(record, step: -1)
    end

    private

    # Relations without an id column (e.g. a read-only model backed by a
    # subquery) can't select it.
    def id_column?
      relation = ordered_scope
      klass = relation.respond_to?(:klass) ? relation.klass : model
      klass.column_names.include?("id")
    rescue ActiveRecord::ActiveRecordError
      false
    end

    def adjacent_record(record, step:)
      return adjacent_record_in_ruby(record, step:) unless neighbours_in_sql?(record)

      ids = neighbour_ids(record)
      id = ids && ids[step]
      return if id.nil?

      context_scope.reorder(nil).find_by(model.primary_key => id)
    end

    # The ids before and after the record's, by step, or nil when the table
    # doesn't show it. The table's order, then the primary key, so ties
    # always fall the same way.
    def neighbour_ids(record)
      @neighbour_ids ||= {}
      return @neighbour_ids[record.id] if @neighbour_ids.key?(record.id)

      connection = model.connection
      key = "#{model.quoted_table_name}.#{connection.quote_column_name(model.primary_key)}"
      window = "OVER (ORDER BY #{[*order_sql(ordered_scope), key].join(", ")})"
      numbered = ordered_scope.unscope(:order, :limit, :offset)
        .reselect(Arel.sql("#{key} AS mensa_id, LAG(#{key}) #{window} AS mensa_previous_id, LEAD(#{key}) #{window} AS mensa_next_id"))
      row = connection.select_one(
        "SELECT mensa_previous_id, mensa_next_id FROM (#{numbered.to_sql}) mensa_neighbours WHERE mensa_id = #{connection.quote(record.id)}"
      )
      @neighbour_ids[record.id] = row && {-1 => row["mensa_previous_id"], 1 => row["mensa_next_id"]}
    end

    # A relation of a model with one primary key, whose rows are what it
    # orders: DISTINCT applies after the window, so its rows are found in Ruby
    def neighbours_in_sql?(record)
      ordered_scope.is_a?(ActiveRecord::Relation) && model.primary_key.is_a?(String) && record.respond_to?(:id) &&
        !ordered_scope.distinct_value && order_sql(ordered_scope)
    end

    # The relation's ORDER BY terms as SQL, nil when one can't be written
    def order_sql(relation)
      relation.order_values.map do |order|
        case order
        when String then order
        when Arel::Nodes::Node, Arel::Attributes::Attribute then model.connection.visitor.compile(order)
        else return nil
        end
      end
    end

    def adjacent_record_in_ruby(record, step:)
      records = ordered_scope.to_a
      index = records.find_index { |candidate| same_record?(candidate, record) }
      return if index.nil?

      adjacent_index = index + step
      return if adjacent_index.negative? || adjacent_index >= records.length

      records[adjacent_index]
    end

    def same_record?(left, right)
      return false if left.nil? || right.nil?

      if left.respond_to?(:id) && right.respond_to?(:id)
        left.id == right.id
      else
        left == right
      end
    end

    def pagy_object
      return if @pagy_details && @records

      collection = selected_scope.is_a?(Array) ? ordered_scope : selected_scope
      options = {anchor_string: 'data-turbo-frame="_self"'}

      if counted? || !collection.is_a?(ActiveRecord::Relation)
        options[:count] = timed_count(collection)
        @pagy_details, @records = pagy(:offset, collection, **options)
        # A page past the last (remembered from another table or record) shows the last
        if options[:count] > 0 && @pagy_details.page > @pagy_details.last
          @pagy_details, @records = pagy(:offset, collection, **options, page: @pagy_details.last)
        end
      else
        # One row more than a page says whether there's a next one
        @pagy_details, @records = pagy(:countless, collection, **options)
        # Past the rows, back to the first page
        @records = @records.load if @records.respond_to?(:load)
        if @pagy_details.page > 1 && @records.empty?
          @pagy_details, @records = pagy(:countless, collection, **options, page: 1)
        end
      end
    end

    # Tables whose count was slow, each logged once
    SLOW_COUNTS = Concurrent::Set.new

    # Counts as Pagy does (a grouped relation's count is a hash, of its
    # groups), and logs a table that's slow to count
    def timed_count(collection)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      count = collection.is_a?(Array) ? collection.size : collection.count(:all)
      count = count.size if count.is_a?(Hash)
      seconds = Process.clock_gettime(Process::CLOCK_MONOTONIC) - started

      threshold = Mensa.config.slow_count
      if threshold && seconds >= threshold && SLOW_COUNTS.add?(self.class.name)
        Mensa.config.logger&.warn(
          "Mensa: counting the rows of #{self.class.name} took #{seconds.round(2)} s " \
          "(Mensa.config.slow_count is #{threshold} s). With `count false` in its definition its pages " \
          "aren't counted: no total, a next page while there are more rows. Logged once per table."
        )
      end
      count
    end

    # Effective ordering for SQL: when the request includes any order[] params
    # (even with blank values), use only those — blank means "explicitly no sort".
    # Falls back to the view/config default only when no order params were sent.
    def effective_order(except: nil)
      result = current_order_provided? ? (current_order || {}) : (config[:order] || {})
      result = result.symbolize_keys.compact_blank.transform_values { |v| v.to_s.downcase }
      clause = result.filter_map { |k, v|
        next if k == except

        col = column(k)
        # Skip orders on unknown names, e.g. from browser state saved for
        # different params.
        next unless col || model_attribute?(k)
        # Columns without SQL can't be sorted on, unless they're explicitly
        # sortable, e.g. on an alias the scope selects
        next if col && !col.sql? && !col.sortable?
        next unless %w[asc desc].include?(v)

        attribute = col&.attribute_for_condition || k
        adapter.order(attribute, v)
      }.join(", ")

      clause.presence && Arel.sql(clause)
    end

    def model_attribute?(name)
      model.respond_to?(:column_names) && model.column_names.include?(name.to_s)
    end

    # Builds an order hash for URL generation. Merges current order with overrides;
    # nil values become "" so they appear in the URL as order[col]= (which tells
    # the server the user explicitly cleared that column's sort direction).
    def order_hash(new_params = {})
      base = current_order&.symbolize_keys || config[:order]&.symbolize_keys || {}
      merged = base.merge(new_params.symbolize_keys)
      merged.transform_values { |v| v.nil? ? "" : v.to_sym }
    end
  end
end
