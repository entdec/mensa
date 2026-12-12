require "mensa/version"
require "mensa/engine"
require "mensa/configuration"
require "mensa/verifier"
require "importmap-rails"

module Mensa
  extend Configurable

  class << self
    # Mensa's deprecations, registered with the app's (Rails.application.deprecators)
    def deprecator
      @deprecator ||= ActiveSupport::Deprecation.new("1.0", "Mensa")
    end

    def for_name(name, config = {})
      instance = class_for_name(name).new(config)
      instance.name = name
      instance
    end

    # A view context of the app's base controller, for rendering tables outside
    # a request (exports, Mensa::Verifier), with the app's (url) helpers
    def offline_view_context(request = nil)
      request ||= ActionDispatch::Request.new(Rack::MockRequest.env_for("http://#{Rails.application.routes.default_url_options[:host] || "localhost"}/"))
      controller = config.base_controller.constantize.new
      controller.set_request!(request)
      controller.set_response!(ActionDispatch::Response.new)
      controller.view_context
    end

    # Whether the page a URL leads to reads a table's state (its controller includes Mensa::TableNavigation), found by
    # the app's routes, an engine's mounted in it too
    def table_navigation?(url)
      path = URI.parse(url.to_s).path
      return false if path.blank?

      route = Rails.application.routes.recognize_path(path, method: :get)
      controller = "#{route[:controller]}_controller".camelize.safe_constantize
      !!controller&.include?(Mensa::TableNavigation)
    rescue ActionController::RoutingError, URI::InvalidURIError
      false
    end

    def class_for_name(name)
      class_name = "#{name}_table".camelcase
      unless class_name.safe_constantize
        module_class_name = name.to_s.split("_", 2).map(&:camelcase).join("::") + "Table"
        class_name = module_class_name if module_class_name.safe_constantize
      end
      Kernel.const_get("::#{class_name}")
    rescue NameError
      raise NotImplementedError, "No '#{name}' table defined."
    end
  end
end
