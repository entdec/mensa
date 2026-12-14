module Mensa
  module ConfigReaders
    extend ActiveSupport::Concern

    included do
      attr_reader :config
    end

    class_methods do
      def defined_by(dsl_class)
        # Lazily-built DSL instance that accumulates configuration.
        define_singleton_method(:dsl_definition) do
          @dsl_definition ||= dsl_class.new(name)
        end

        # The configuration. With a block, the old way of writing a table's
        # definition (`definition do ... end`), which the class body does now
        define_singleton_method(:definition) do |&block|
          if block
            Mensa.deprecator.warn(
              "`definition do ... end` in #{name || "a table"} is deprecated: write what's in it directly in the " \
              "class body (`model User`, `column :name`, ...), it works the same"
            )
            dsl_definition.instance_eval(&block)
          end
          dsl_definition.config
        end

        # The DSL in the class body: unknown class-level calls go to it
        define_singleton_method(:method_missing) do |method_name, *args, **kwargs, &block|
          if dsl_definition.respond_to?(method_name)
            dsl_definition.public_send(method_name, *args, **kwargs, &block)
          else
            super(method_name, *args, **kwargs, &block)
          end
        end

        define_singleton_method(:respond_to_missing?) do |method_name, include_private = false|
          dsl_definition.respond_to?(method_name, include_private) || super(method_name, include_private)
        end
      end

      # Set call to false to avoid immediate execution of Procs, memoize to
      # true to execute one only the first time it's asked for
      def config_reader(name, call: true, cast: nil, memoize: false)
        key = name.to_s.delete("?").to_sym
        read = lambda do |object|
          value = object.config[key]
          value = (call == true && value.is_a?(Proc)) ? object.instance_exec(&value) : value
          cast ? value.send(cast) : value
        end
        return define_method(name) { read.call(self) } unless memoize

        variable = :"@config_#{key}"
        define_method(name) do
          return instance_variable_get(variable) if instance_variable_defined?(variable)

          instance_variable_set(variable, read.call(self))
        end
      end
    end
  end
end
