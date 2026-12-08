# The miniature in the first-visit hero: every widget as a small card, at the
# place the layout planner really gives it on the dashboard and for
# three of the sample goals. Nothing here is drawn by hand: the positions
# are LayoutPlanner output, scaled down. The view writes them out as CSS
# custom properties and one stylesheet animation moves the cards from layout
# to layout.
#
# Units: one column wide, one widget row tall. A step heading's row is
# shorter than a widget row, as it is on the real page.
class HeroScene
  GOALS = %w[investigate_failures settlement_report merchant_refunds].freeze
  HEADING_ROW = 0.42
  VIEW = 5.55           # rows of the page the scene shows; below that is the dock
  DOCK_TOP = 5.82       # where parked widgets collect, in rows from the top
  DOCK_CHIP = [ 1.0, 0.32 ].freeze
  DOCK_PER_ROW = 11     # more than this many parked widgets and the last ones are not drawn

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
  Cell = Data.define(:id, :kind, :width, :height, :frames)
  Scene = Data.define(:captions, :cells, :headings)

  def self.build(registry: Widgets.registry) = new(registry).build

  # The planner is a pure function of the registry, so one build serves
  # every request.
  def self.cached = (@cached ||= build)

  def initialize(registry)
    @registry = registry
  end

  def build
    intents = [ nil ] + GOALS.map { |name| SampleIntents.fetch(name) }
    plans = intents.map { |intent| LayoutPlanner.plan(intent: intent, registry: @registry, viewport: :desktop) }
    captions = [ "The dashboard" ] + GOALS.map { |name| SampleIntents::ALL.fetch(name)[:goal_text] }
    tops = plans.map { |plan| row_tops(plan) }

    # One card per widget, sized as on the dashboard, whether the overview
    # shows it or keeps it in the widget library.
    cells = @registry.declarations.map do |declaration|
      width, height = declaration.dashboard_span
      frames = plans.each_with_index.map { |plan, index| widget_frame(plan, tops[index], declaration.id, width, height) }
      Cell.new(id: declaration.id, kind: KINDS.fetch(declaration.id, :list), width: width, height: height, frames: frames)
    end
    Scene.new(captions: captions, cells: cells, headings: headings(plans, tops))
  end

  private

  # How far down each grid row starts, with heading rows counted short.
  def row_tops(plan)
    heading_rows = plan.steps.filter_map(&:row)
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
    if placement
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
    count = plans.map { |plan| plan.steps.count(&:row) }.max
    Array.new(count) do |step|
      plans.each_with_index.map do |plan, index|
        row = plan.steps.select(&:row)[step]&.row
        top = row && tops[index].fetch(row)
        top && top < VIEW - 0.3 ? [ top.round(3), 1 ] : [ 0, 0 ]
      end
    end
  end
end
