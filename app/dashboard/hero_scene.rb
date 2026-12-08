# The home page's miniatures: every widget as a small card, at the place the
# layout planner really gives it. Nothing here is drawn by hand: the
# positions are LayoutPlanner output, scaled down. The view writes them out
# as CSS custom properties, one set per layout, and the page moves the cards
# from layout to layout by changing which set is in use.
#
# Three miniatures are built:
#   :hero          the dashboard, then the sample goals the hero types in turn
#   :before_after  the dashboard and the flagship goal, for the scrubber
#   :profiles      the flagship goal in each accessibility profile
#
# Units: one column wide, one widget row tall. A step heading's row is
# shorter than a widget row, as it is on the real page.
class HeroScene
  GOALS = %w[investigate_failures investigate_kaveri merchant_refunds settlement_report].freeze
  FLAGSHIP = "investigate_failures"
  PROFILE_NAMES = { default: "Default", low_vision: "Low vision", keyboard_only: "Keyboard only",
                    reduced_motion: "Reduced motion", simplified: "Simplified" }.freeze
  HEADING_ROW = 0.42
  VIEW = 5.55           # rows of the page the scene shows; below that is the dock
  DOCK_TOP = 5.82       # where parked widgets collect, in rows from the top
  DOCK_CHIP = [ 1.0, 0.32 ].freeze
  DOCK_PER_ROW = 11     # more than this many parked widgets and the last ones are not drawn
  LATER = VIEW + 0.4    # where a widget of a later step waits, out of sight, in a one-step-at-a-time layout

  # What each widget is mostly made of, for the picture on its card.
  KINDS = {
    figure: %w[kpi_gmv kpi_success_rate kpi_failed retry_recovery settlement_summary],
    chart: %w[volume_timeline method_failure_rates latency_percentiles],
    heat: %w[bank_hour_heatmap],
    bars: %w[failure_reasons top_merchants merchant_impact],
    table: %w[failed_transactions bank_health refund_queue settlement_batches merchant_detail],
    list: %w[alerts events_feed resolution_actions]
  }.flat_map { |kind, ids| ids.map { |id| [ id, kind ] } }.to_h.freeze

  # frames: for each layout, [x, y, x scale, y scale, opacity].
  # moves: for each layout, whether widgets travel into it (false: the
  # plan asks for no motion, and the cards cross-fade instead).
  Cell = Data.define(:id, :kind, :width, :height, :frames)
  Scene = Data.define(:captions, :cells, :headings, :moves)
  Layout = Data.define(:caption, :plan)

  def self.build(kind = :hero, registry: Widgets.registry) = new(registry).build(layouts(kind, registry))

  # The planner is a pure function of the registry, so one build serves
  # every request.
  def self.cached(kind = :hero) = ((@cached ||= {})[kind] ||= build(kind))

  def self.layouts(kind, registry)
    plan = ->(name, profile = :default) { LayoutPlanner.plan(intent: name && SampleIntents.fetch(name), registry: registry, viewport: :desktop, profile: profile) }
    case kind
    when :hero then [ Layout.new("The dashboard", plan.call(nil)), *GOALS.map { |name| Layout.new(goal_text(name), plan.call(name)) } ]
    when :before_after then [ Layout.new("The dashboard", plan.call(nil)), Layout.new(goal_text(FLAGSHIP), plan.call(FLAGSHIP)) ]
    when :profiles then LayoutPlanner::PROFILES.map { |profile| Layout.new(PROFILE_NAMES.fetch(profile), plan.call(FLAGSHIP, profile)) }
    else raise ArgumentError, "unknown scene #{kind.inspect}"
    end
  end

  def self.goal_text(name) = SampleIntents::ALL.fetch(name)[:goal_text]

  def initialize(registry)
    @registry = registry
  end

  def build(layouts)
    plans = layouts.map(&:plan)
    tops = plans.map { |plan| row_tops(plan) }

    # One card per widget, sized as on the dashboard, whether the overview
    # shows it or keeps it in the widget library.
    cells = @registry.declarations.map do |declaration|
      width, height = declaration.dashboard_span
      frames = plans.each_with_index.map { |plan, index| widget_frame(plan, tops[index], declaration.id, width, height) }
      Cell.new(id: declaration.id, kind: KINDS.fetch(declaration.id, :list), width: width, height: height, frames: frames)
    end
    Scene.new(captions: layouts.map(&:caption), cells: cells, headings: headings(plans, tops), moves: plans.map { |plan| plan.motion == :move })
  end

  private

  # A layout shown one step at a time (low vision and simplified, on every
  # screen) is drawn as the screen first shows it: its first step only.
  def stepped?(plan) = LayoutPlanner::PROFILE_RULES.fetch(plan.profile)[:stepped_on].include?(plan.viewport) && plan.intent.present?
  def shown_steps(plan) = stepped?(plan) ? plan.steps.first(1) : plan.steps

  # How far down each grid row starts, with heading rows counted short.
  def row_tops(plan)
    heading_rows = shown_steps(plan).filter_map(&:row)
    top = 0.0
    (1..plan.rows).to_h do |row|
      start = top
      top += heading_rows.include?(row) ? HEADING_ROW : 1
      [ row, start ]
    end
  end

  # width, height: the card's own size (its dashboard span); each frame
  # scales the card from that.
  def widget_frame(plan, tops, id, width, height)
    placement = plan.placement(id)
    if placement && stepped?(plan) && placement.step != plan.steps.first.key
      # A later step: waiting below the screen, out of sight.
      [ placement.col - 1, LATER, placement.col_span.fdiv(width), 1.0, 0 ]
    elsif placement
      # The scene's dock covers the bottom of the page: a card that reaches
      # it is cut short, and one below it is not drawn.
      top = tops.fetch(placement.row)
      shown = [ placement.row_span, VIEW - top ].min
      [ placement.col - 1, top, placement.col_span.fdiv(width), [ shown, 0.05 ].max.fdiv(height), shown > 0.3 ? 1 : 0 ]
    else
      # Parked: a small chip in the dock row.
      index = plan.parked.index { |entry| entry.widget_id == id }
      [ 0.14 + [ index, DOCK_PER_ROW - 1 ].min * (DOCK_CHIP[0] + 0.07), DOCK_TOP,
        DOCK_CHIP[0].fdiv(width), DOCK_CHIP[1].fdiv(height), index < DOCK_PER_ROW ? 0.85 : 0 ]
    end.map { |number| number.round(3) }
  end

  # One thin bar per step heading; invisible in a layout that has fewer steps.
  def headings(plans, tops)
    count = plans.map { |plan| shown_steps(plan).count(&:row) }.max
    Array.new(count) do |step|
      plans.each_with_index.map do |plan, index|
        row = shown_steps(plan).select(&:row)[step]&.row
        top = row && tops[index].fetch(row)
        top && top < VIEW - 0.3 ? [ top.round(3), 1 ] : [ 0, 0 ]
      end
    end
  end
end
