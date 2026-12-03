# The dashboard page. With no goal it is the planner's default plan: all 20
# widgets. With ?goal=<sample name> the server renders that goal's plan
# directly, so a reload or a shared link shows the workspace with no flash.
#
# The server cannot see the window, so the browser stores its viewport class
# (desktop, tablet or phone) in a cookie and the plan is made for that.
#
# ?size=compact|standard|expanded forces one size variant on every widget,
# to preview and test the size variants.
class DashboardController < ApplicationController
  # One widget on the page: placed on the grid, or parked in the dock.
  Slot = Data.define(:widget, :placement, :parked)

  def show
    @seeded = Transaction.exists?
    return unless @seeded
    return redirect_to(root_path) if params[:goal].present? && SampleIntents.names.exclude?(params[:goal])

    @goal = params[:goal].presence
    intent = @goal && SampleIntents.fetch(@goal)
    @goals = SampleIntents::ALL.transform_values { |sample| { label: sample[:goal_text], intent: sample } }
    @context = intent ? DashboardContext.for_intent(intent) : DashboardContext.new
    @demo_day = @context.day
    @forced_size = params[:size].presence_in(Widgets::SIZE_NAMES.map(&:to_s)) unless intent
    @plan = LayoutPlanner.plan(
      intent: intent, registry: Widgets.registry,
      # The full dashboard is always planned for desktop: its CSS adapts the
      # same spans to narrower screens without a new plan.
      viewport: intent ? viewport_from_cookie : :desktop,
      entity_labels: intent ? EntityLabels.lookup(intent.entities).labels : {}
    )
    @slots = slots_for(@plan)
  end

  private

  def viewport_from_cookie
    cookies[:morph_viewport].presence_in(LayoutPlanner::VIEWPORTS.keys.map(&:to_s))&.to_sym || :desktop
  end

  # Placed widgets in plan order, then parked ones. Parked widgets are
  # rendered too (hidden), so restoring one never shows an empty box.
  def slots_for(plan)
    placed = plan.placements.map do |placement|
      Slot.new(widget: build_widget(placement.widget_id, @forced_size || placement.size), placement: placement, parked: nil)
    end
    parked = plan.parked.map do |entry|
      Slot.new(widget: build_widget(entry.widget_id, nil), placement: nil, parked: entry)
    end
    placed + parked
  end

  def build_widget(id, size)
    Widgets.widget_class(id).new(@context, size: size)
  end
end
