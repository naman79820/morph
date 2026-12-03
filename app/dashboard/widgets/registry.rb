module Widgets
  # An ordered collection of widget declarations. The layout planner takes a
  # registry as input and never looks at widget classes or views.
  #
  # Each Declaration validates its own fields when it is built (known task
  # types and stages, all three sizes, spans inside the grid). The registry
  # adds the checks that need the whole set: unique ids, and a view for
  # every widget. An initializer runs validate! at boot.
  class Registry
    Invalid = Class.new(StandardError)

    # Files in app/dashboard/widgets that are not widgets.
    SUPPORT_FILES = %w[base declaration registry].freeze

    attr_reader :declarations

    # Builds the registry from the widget classes on disk: the curated
    # `order` first, then any other widget alphabetically.
    def self.discover(dir: Rails.root.join("app/dashboard/widgets"), order: Widgets::ORDER)
      on_disk = dir.glob("*.rb").map { |file| file.basename(".rb").to_s } - SUPPORT_FILES
      missing = order - on_disk
      raise Invalid, "Widgets::ORDER lists widgets with no class file: #{missing.join(', ')}" if missing.any?

      declarations = (order + (on_disk - order).sort).map do |name|
        declaration = Widgets.widget_class(name).declaration
        raise Invalid, "app/dashboard/widgets/#{name}.rb must call declare" if declaration.nil?
        raise Invalid, "#{name}.rb declares id #{declaration.id.inspect}; the id must match the file name" if declaration.id != name
        declaration
      end
      new(declarations)
    end

    def initialize(declarations)
      @declarations = declarations.dup.freeze
      @by_id = @declarations.index_by { |d| d.respond_to?(:id) ? d.id : nil }
    end

    def ids = declarations.map(&:id)
    def fetch(id) = @by_id.fetch(id.to_s)
    def include?(id) = @by_id.key?(id.to_s)
    def size = declarations.size

    # A new registry with extra declarations appended (used by specs to
    # prove a new widget gets planned without touching the planner).
    def with(*extra) = self.class.new(declarations + extra)

    # Everything wrong with this set of declarations, as readable sentences.
    # view_dir, when given, also requires a partial for every widget.
    def problems(view_dir: nil)
      problems = []
      declarations.each do |d|
        problems << "#{d.inspect} is not a Widgets::Declaration" unless d.is_a?(Declaration)
      end
      valid = declarations.grep(Declaration)
      valid.map(&:id).tally.each do |id, count|
        problems << "widget id #{id.inspect} is declared #{count} times" if count > 1
      end
      if view_dir
        valid.each do |d|
          partial = Pathname(view_dir).join("_#{d.id}.html.erb")
          problems << "widget #{d.id.inspect} has no view at #{partial.relative_path_from(Rails.root)}" unless partial.exist?
        end
      end
      problems
    end

    def validate!(view_dir: nil)
      found = problems(view_dir: view_dir)
      raise Invalid, "Invalid widget registry:\n  - #{found.join("\n  - ")}" if found.any?
      self
    end
  end
end
