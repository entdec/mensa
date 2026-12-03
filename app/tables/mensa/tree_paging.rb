# frozen_string_literal: true

module Mensa
  # A tree's pages (Mensa::Tree), which differ in size, with what the paging
  # line asks of Pagy: the rows' count, from and to, the last page, and the
  # pages' links (from a Pagy of one item per page)
  class TreePaging
    attr_reader :page

    def initialize(pages:, page:, request:)
      @pages = pages
      @page = page
      @request = request
    end

    def count = @pages.sum { it[:rows] }

    def last = [@pages.size, 1].max

    def from
      return 0 if @pages.empty?

      @pages.first(page - 1).sum { it[:rows] } + 1
    end

    def to = @pages.first(page).sum { it[:rows] }

    def series_nav(**)
      pagy.series_nav(**)
    end

    private

    def pagy
      @pagy ||= Pagy::Offset.new(count: last, limit: 1, page: page, request: Pagy::Request.new({request: @request}))
    end
  end
end
