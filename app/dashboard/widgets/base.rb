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

    # The label for the time range this widget's figures cover. nil means
    # "the goal's own range" (today, yesterday...). A widget that shows
    # something else, such as what is open right now, says so.
    def range_label = nil

    # :ready, :empty (nothing to show for this time range and these
    # filters) or :error (its queries failed). One failing widget must not
    # take the page down with it, so the failure is logged and shown in
    # the widget's own box.
    def state
      @state ||= empty? ? :empty : :ready
    rescue StandardError => error
      Rails.logger.error("[widget #{id}] #{error.class}: #{error.message}")
      @state = :error
    end

    # True when everything the widget loaded is blank: no rows, and every
    # count and total zero. Labels and timestamps alone are not content.
    def empty? = !content?(locals)

    def render_in(view_context)
      view_context.render(partial: "widgets/frame", locals: { widget: self })
    end

    private

    def content?(value)
      case value
      when Numeric then !value.zero?
      when Hash then value.values.any? { |inner| content?(inner) }
      when Enumerable then value.any? { |inner| content?(inner) }
      when nil, true, false, String, Symbol, Time, Date, ActiveSupport::TimeWithZone, ActiveSupport::Duration then false
      else value.respond_to?(:to_h) ? content?(value.to_h) : true # a record or other object
      end
    end

    def load(_context)
      raise NotImplementedError, "#{self.class} must implement load(context)"
    end
  end
end
