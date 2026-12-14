# frozen_string_literal: true

module Mensa
  # Shows rows as a tree (`tree parent: :parent_id, position: :position`):
  # depth first, each row after its parent, siblings by their position (then
  # primary key). A filter or search shows the rows that match and their
  # ancestors, which are there for context only (Row#context?). Pages are
  # whole top-level subtrees, as many as fit in tree_page_size rows; one that
  # is larger is a page of its own.
  #
  # One recursive query, over the table's scope, gives every row shown its
  # depth, its path (its rank among its siblings at each level, so ordering by
  # it is depth first), the rank of its top-level row, whether it matched and
  # whether it has children shown. The path's form is the database adapter's.
  module Tree
    extend ActiveSupport::Concern

    TREE_ALIAS = "mensa_tree"
    # A deeper tree has a parent pointing back into itself
    MAX_DEPTH = 100

    def tree?
      config[:tree].present? && context_scope.is_a?(ActiveRecord::Relation)
    end

    def tree_parent_column
      (config.dig(:tree, :parent) || :parent_id).to_s
    end

    def tree_position_column
      config.dig(:tree, :position)&.to_s
    end

    def tree_page_size
      [config[:tree_page_size].to_i, 1].max
    end

    # The subquery giving each row shown its place: id, depth, path, root_rank,
    # matched, children
    def tree_sql
      @tree_sql ||= build_tree_sql
    end

    # Joined to the scope: only the rows shown, in the tree's order. Joined as
    # an Arel node, not a string: Rails counts the tables named in a string
    # join, and the scope's own joins are in the subquery, so its associations
    # would be given other aliases than the columns use
    def tree_ordered_scope
      table = model.arel_table
      tree = Arel::Nodes::TableAlias.new(Arel::Nodes::Grouping.new(Arel.sql(tree_sql)), TREE_ALIAS)
      join = Arel::Nodes::InnerJoin.new(tree, Arel::Nodes::On.new(tree[:id].eq(table[model.primary_key])))
      context_scope.joins(join).reorder(Arel.sql("#{TREE_ALIAS}.path"))
    end

    def tree_selects
      [
        Arel.sql("#{TREE_ALIAS}.depth AS mensa_tree_depth"),
        Arel.sql("#{TREE_ALIAS}.children AS mensa_tree_children"),
        Arel.sql("#{TREE_ALIAS}.matched AS mensa_tree_matched")
      ]
    end

    # The pages: the first and last top-level rank of each, and its rows
    def tree_pages
      @tree_pages ||= begin
        counts = model.connection.select_rows("SELECT root_rank, COUNT(*) FROM (#{tree_sql}) #{TREE_ALIAS} GROUP BY root_rank ORDER BY root_rank")
        pages = []
        counts.each do |root, count|
          root = root.to_i
          count = count.to_i
          if pages.empty? || pages.last[:rows] + count > tree_page_size
            pages << {first: root, last: root, rows: count}
          else
            pages.last[:last] = root
            pages.last[:rows] += count
          end
        end
        pages
      end
    end

    def tree_page_number
      page = current_page.to_i
      page.clamp(1, [tree_pages.size, 1].max)
    end

    def tree_paged_scope
      page = tree_pages[tree_page_number - 1]
      return selected_scope.none unless page

      selected_scope.where(Arel.sql("#{TREE_ALIAS}.root_rank BETWEEN #{page[:first].to_i} AND #{page[:last].to_i}"))
    end

    def tree_paging
      @tree_paging ||= Mensa::TreePaging.new(pages: tree_pages, page: tree_page_number, request: request)
    end

    private

    def build_tree_sql
      connection = model.connection
      model_table = model.quoted_table_name
      primary_key = "#{model_table}.#{connection.quote_column_name(model.primary_key)}"
      parent = "#{model_table}.#{connection.quote_column_name(tree_parent_column)}"
      position = tree_position_column ? "#{model_table}.#{connection.quote_column_name(tree_position_column)}" : adapter.null_integer

      base = context_scope.unscope(:select, :order, :limit, :offset)
        .select(Arel.sql("DISTINCT #{primary_key} AS id, #{parent} AS parent_id, #{position} AS position"))
      matched = filtered_scope.unscope(:select, :order, :limit, :offset).select(Arel.sql(primary_key))
      filtering = current_query.present? || active_filters.any?

      # Without a filter every row is shown and matches; with one, the matches
      # and their ancestors
      visible = if filtering
        <<~SQL
          mensa_up(id, depth) AS (
            SELECT id, 0 FROM mensa_base WHERE id IN (SELECT id FROM mensa_matched)
            UNION
            SELECT mensa_base.parent_id, mensa_up.depth + 1 FROM mensa_base JOIN mensa_up ON mensa_base.id = mensa_up.id
            WHERE mensa_base.parent_id IS NOT NULL AND mensa_up.depth < #{MAX_DEPTH}
          ),
          mensa_visible AS (
            SELECT mensa_base.*, mensa_base.id IN (SELECT id FROM mensa_matched) AS matched FROM mensa_base
            WHERE mensa_base.id IN (SELECT id FROM mensa_up)
          ),
        SQL
      else
        "mensa_visible AS (SELECT mensa_base.*, TRUE AS matched FROM mensa_base),\n"
      end

      # A row is at the top when its parent isn't shown. Its rank among its
      # siblings is sibling_rank, as RANK is a function in MySQL
      <<~SQL.squish
        WITH RECURSIVE
          mensa_base AS (#{base.to_sql}),
          mensa_matched AS (#{filtering ? matched.to_sql : "SELECT id FROM mensa_base WHERE 1 = 0"}),
          #{visible}
          mensa_rooted AS (
            SELECT mensa_visible.*,
              mensa_visible.parent_id IS NULL OR NOT EXISTS (SELECT 1 FROM mensa_visible parents WHERE parents.id = mensa_visible.parent_id) AS root
            FROM mensa_visible
          ),
          mensa_ranked AS (
            SELECT mensa_rooted.*,
              ROW_NUMBER() OVER (PARTITION BY CASE WHEN mensa_rooted.root THEN NULL ELSE mensa_rooted.parent_id END
                ORDER BY #{adapter.order("mensa_rooted.position", "asc")}, mensa_rooted.id) AS sibling_rank
            FROM mensa_rooted
          ),
          mensa_walk(id, depth, path, root_rank) AS (
            SELECT id, 0, #{adapter.tree_path("sibling_rank")}, sibling_rank FROM mensa_ranked WHERE root
            UNION ALL
            SELECT mensa_ranked.id, mensa_walk.depth + 1, #{adapter.tree_path_append("mensa_walk.path", "mensa_ranked.sibling_rank")}, mensa_walk.root_rank
            FROM mensa_ranked JOIN mensa_walk ON mensa_ranked.parent_id = mensa_walk.id
            WHERE NOT mensa_ranked.root AND mensa_walk.depth < #{MAX_DEPTH}
          )
        SELECT mensa_walk.id, mensa_walk.depth, mensa_walk.path, mensa_walk.root_rank, mensa_ranked.matched,
          EXISTS (SELECT 1 FROM mensa_visible children WHERE children.parent_id = mensa_walk.id) AS children
        FROM mensa_walk JOIN mensa_ranked ON mensa_ranked.id = mensa_walk.id
      SQL
    end
  end
end
