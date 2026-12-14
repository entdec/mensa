# frozen_string_literal: true

module Mensa
  module ParamPill
    # The pill of a param the table is given as its context: fixed, so it has
    # no controller (it's never sent as a filter) and can't be changed or
    # removed. Behind the eye, with the filters of the view.
    class Component < ::Mensa::ApplicationComponent
      with_collection_parameter :param

      attr_reader :param

      def initialize(param:)
        @param = param
      end
    end
  end
end
