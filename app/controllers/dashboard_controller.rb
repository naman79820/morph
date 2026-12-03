# The static dashboard: the planner's default plan (no intent), which is all
# 20 widgets at their default sizes.
# ?size=compact|standard|expanded forces one size variant on every widget,
# to preview and test the size variants.
class DashboardController < ApplicationController
  def show
    @seeded = Transaction.exists?
    return unless @seeded

    @context = DashboardContext.new
    @demo_day = @context.day
    @forced_size = params[:size].presence_in(Widgets::SIZE_NAMES.map(&:to_s))
    # The server cannot know the viewport, so it renders order and sizes
    # from the plan and lets the CSS grid place them; the planner's packing
    # follows the same rule as the grid (see spec/system/default_plan_spec.rb).
    plan = LayoutPlanner.plan(intent: nil, registry: Widgets.registry, viewport: :desktop)
    @widgets = plan.placements.map do |placement|
      Widgets.widget_class(placement.widget_id).new(@context, size: @forced_size || placement.size)
    end
  end
end
