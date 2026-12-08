module Widgets
  # The metadata every widget declares. The layout planner reads only this,
  # so adding a widget needs just its class, declaration and view.
  #
  #   purpose       what it shows, as the start of a plain-language reason
  #                 ("Shows the failure rate for each bank in each hour")
  #   serves        task type => affinity 0..1 (how well it fits that task)
  #   stage         role in a task flow (Widgets::STAGES)
  #   entities      DashboardContext entity filters the widget honours
  #   reads         tables it queries
  #   sizes         size name => [column span, row span] on the 12-column grid
  #   default_size  size on the dashboard (no goal); a widget whose default
  #                 size is compact is one of the dashboard's headline tiles
  #   dashboard     [column span, row span] on the dashboard only, when that
  #                 differs from the default size's span. A goal's workspace
  #                 never reads it: there the span comes from `sizes`
  #   area          the part of the business it belongs to (Widgets::AREAS);
  #                 the widget library groups parked widgets by it
  #   urgency_boost extra score when the intent is urgent
  #   frame_sizes   sizes that will lazy-load extra data via a Turbo Frame
  Declaration = Data.define(:id, :title, :purpose, :serves, :stage, :entities, :reads,
                            :sizes, :default_size, :dashboard, :area, :urgency_boost, :frame_sizes) do
    def initialize(id:, title:, serves:, stage:, reads:, sizes:, purpose: nil, default_size: :standard,
                   dashboard: nil, area: :payments, entities: [], urgency_boost: 0.0, frame_sizes: [])
      unknown_tasks = serves.keys - Widgets::TASK_TYPES
      raise ArgumentError, "#{id}: unknown task types #{unknown_tasks}" if unknown_tasks.any?
      raise ArgumentError, "#{id}: affinities must be 0..1" unless serves.values.all? { |v| v.between?(0, 1) }
      raise ArgumentError, "#{id}: unknown stage #{stage}" unless Widgets::STAGES.include?(stage)
      raise ArgumentError, "#{id}: needs all sizes #{Widgets::SIZE_NAMES}" unless sizes.keys.sort == Widgets::SIZE_NAMES.sort
      (sizes.values + [ dashboard ].compact).each do |cols, rows|
        raise ArgumentError, "#{id}: bad span #{[ cols, rows ]}" unless cols.between?(1, Widgets::GRID_COLUMNS) && rows.between?(1, 4)
      end
      raise ArgumentError, "#{id}: unknown default size #{default_size}" unless Widgets::SIZE_NAMES.include?(default_size)
      raise ArgumentError, "#{id}: unknown area #{area}" unless Widgets::AREAS.key?(area)
      raise ArgumentError, "#{id}: urgency_boost must be 0..1" unless urgency_boost.between?(0, 1)
      unknown_entities = entities - DashboardContext::ENTITY_KINDS
      raise ArgumentError, "#{id}: unknown entities #{unknown_entities}" if unknown_entities.any?

      super(id: id.to_s, title:, purpose: purpose || title, serves:, stage:, entities:, reads:, sizes:,
            default_size:, dashboard:, area:, urgency_boost:, frame_sizes:)
    end

    # [column span, row span] on the dashboard (no goal).
    def dashboard_span = dashboard || sizes.fetch(default_size)

    # One of the dashboard's headline figures: a tile, not a panel.
    def headline? = default_size == :compact
  end
end
