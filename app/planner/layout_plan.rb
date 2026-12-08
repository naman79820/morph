# The planner's answer: where every widget goes for one intent and viewport.
# Plain value objects that serialise to JSON for the browser, which only has
# to copy size, column, row and spans onto each widget.
#
#   viewport  :phone | :tablet | :desktop     columns  1 | 6 | 12
#   device    :touch | :pointer (a phone, or a mouse and keyboard)
#   density   :compact | :comfortable | :spacious
#   flow      :scroll (every step down one page) or :stepped (one step on
#             screen at a time; each step's rows then start at 1)
#   motion    :move (widgets travel to their new place) or :none
#   steps     the step navigation, in order; `row` is the grid row of the
#             step's heading (nil on the full dashboard, which has none) and
#             `rows` is how many grid rows the step uses
#   placements  widgets on the grid; col and row are 1-based. `parts` is the
#             score broken into the planner's formula; `feedback_note` says
#             so when the visitor's own feedback changed the widget's place
#   rows      how many grid rows the plan uses, headings included
#   parked    widgets left in the dock, with the reason
#   controls  the simulated controls the goal offers, best first, with the
#             reason for each (ControlPlanner)
#   factors   the brief's factors that shaped this plan, each with what it
#             changed (PlanFactors), for "Why this layout"
LayoutPlan = Data.define(:intent, :viewport, :device, :profile, :density, :columns, :rows, :flow, :motion, :steps,
                         :placements, :parked, :controls, :factors) do
  def placement(widget_id) = placements.find { |p| p.widget_id == widget_id.to_s }
  def placed?(widget_id) = !placement(widget_id).nil?
  def parked_entry(widget_id) = parked.find { |p| p.widget_id == widget_id.to_s }
  def step(key) = steps.find { |s| s.key == key.to_sym }
  def factor(key) = factors.find { |f| f.key == key.to_sym }

  # "Task: Investigate · Urgency: High · Screen: Desktop · ...": the factors
  # in play, in one line.
  def summary = factors.map { |f| "#{f.label}: #{f.short}" }.join(" · ")

  def as_json(*)
    {
      intent: intent&.to_h, viewport: viewport, device: device, profile: profile, density: density, columns: columns, rows: rows,
      flow: flow, motion: motion,
      steps: steps.map(&:to_h), placements: placements.map(&:to_h), parked: parked.map(&:to_h),
      controls: controls.map(&:to_h), factors: factors.map(&:to_h), summary: summary
    }.as_json
  end
end

LayoutPlan::Step = Data.define(:key, :title, :widget_ids, :row, :rows)
LayoutPlan::Placement = Data.define(:widget_id, :size, :col, :row, :col_span, :row_span,
                                    :order, :step, :score, :reason, :parts, :pinned, :feedback_note)
LayoutPlan::Parked = Data.define(:widget_id, :score, :reason, :parts, :feedback_note)
# One factor: its name, a short value for the summary line, a longer
# value, and what it changed in this plan.
LayoutPlan::Factor = Data.define(:key, :label, :short, :value, :effect)
