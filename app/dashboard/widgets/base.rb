module Widgets
  # Base class for all widgets. A subclass calls `declare` once and
  # implements `load(context)`, returning the locals for its partial.
  # Rendering is `render widget` in a view (render_in below).
  class Base
    class << self
      attr_reader :declaration

      def declare(**attributes)
        @declaration = Declaration.new(**attributes)
      end
    end

    attr_reader :context, :size

    def initialize(context, size: nil)
      @context = context
      @size = (size || declaration.default_size).to_sym
    end

    def declaration = self.class.declaration
    def id = declaration.id
    def title = declaration.title

    # [column span, row span] for the current size variant.
    def span = declaration.sizes.fetch(size)

    def locals
      @locals ||= load(context)
    end

    def partial = "widgets/#{id}"

    def render_in(view_context)
      view_context.render(partial: "widgets/frame", locals: { widget: self })
    end

    private

    def load(_context)
      raise NotImplementedError, "#{self.class} must implement load(context)"
    end
  end
end
