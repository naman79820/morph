module Widgets
  # The metadata every widget declares. The layout planner (Task 2) reads
  # only this, so adding a widget needs just its class, declaration and view.
  #
  #   serves        task type => affinity 0..1
  #   stage         role in a task flow (Widgets::STAGES)
  #   entities      DashboardContext entity filters the widget honours
  #   reads         tables it queries
  #   sizes         size name => [column span, row span] on the 12-column grid
  #   default_size  size on the static dashboard
  #   urgency_boost extra score when an alert makes the intent urgent
  #   frame_sizes   sizes that will lazy-load extra data via a Turbo Frame
  Declaration = Data.define(:id, :title, :serves, :stage, :entities, :reads,
                            :sizes, :default_size, :urgency_boost, :frame_sizes) do
    def initialize(id:, title:, serves:, stage:, reads:, sizes:, default_size: :standard,
                   entities: [], urgency_boost: 0.0, frame_sizes: [])
      unknown_tasks = serves.keys - Widgets::TASK_TYPES
      raise ArgumentError, "#{id}: unknown task types #{unknown_tasks}" if unknown_tasks.any?
      raise ArgumentError, "#{id}: affinities must be 0..1" unless serves.values.all? { |v| v.between?(0, 1) }
      raise ArgumentError, "#{id}: unknown stage #{stage}" unless Widgets::STAGES.include?(stage)
      raise ArgumentError, "#{id}: needs all sizes #{Widgets::SIZE_NAMES}" unless sizes.keys.sort == Widgets::SIZE_NAMES.sort
      sizes.each_value do |cols, rows|
        raise ArgumentError, "#{id}: bad span #{[ cols, rows ]}" unless cols.between?(1, Widgets::GRID_COLUMNS) && rows.between?(1, 4)
      end
      unknown_entities = entities - DashboardContext::ENTITY_KINDS
      raise ArgumentError, "#{id}: unknown entities #{unknown_entities}" if unknown_entities.any?

      super(id: id.to_s, title:, serves:, stage:, entities:, reads:, sizes:,
            default_size:, urgency_boost:, frame_sizes:)
    end
  end
end
