# The dashboard page, at /app. With no goal it is the planner's default plan: a calm
# overview, with the other widgets parked in the widget library.
# With ?goal=<typed text> the goal goes through the intent engine
# and the server renders its plan directly, so a reload or a shared link
# shows the workspace with no flash. A goal that is not understood renders
# the dashboard with the engine's message.
#
# The server cannot see the window, so the browser stores its viewport class
# (desktop, tablet or phone) and its device (touch or a mouse) in cookies
# and the plan is made for those.
#
# ?size=compact|standard|expanded forces one size variant on every widget,
# to preview and test the size variants.
class DashboardController < ApplicationController
  # One widget on the page: placed on the grid, or parked in the widget library.
  Slot = Data.define(:widget, :placement, :parked)

  def show
    @seeded = Transaction.exists?
    return unless @seeded

    catalog = EntityCatalog.from_database
    intent, labels = understand(params[:goal].to_s.squish.presence, catalog)
    @suggestions = SampleIntents::ALL.values.pluck(:goal_text)
    @token_options = catalog.options.slice(:banks, :merchants, :payment_methods, :failure_reasons)
    @context = intent ? DashboardContext.for_intent(intent) : DashboardContext.new
    @context_key = DashboardContext.key_for(intent)
    @demo_day = @context.day
    @forced_size = params[:size].presence_in(Widgets::SIZE_NAMES.map(&:to_s)) unless intent
    stored = planner_feedback(intent&.task_type)
    # The size preview shows every widget, so none may stay in the library.
    stored = { weights: {}, pinned: { Widgets::DASHBOARD => Widgets.registry.ids }, dismissed: {} } if @forced_size
    @plan = LayoutPlanner.plan(
      intent: intent, registry: Widgets.registry,
      weights: stored[:weights], pinned: stored[:pinned], dismissed: stored[:dismissed],
      # The dashboard is always planned for desktop: its CSS adapts the
      # same spans to narrower screens without a new plan.
      viewport: intent ? viewport_from_cookie : :desktop, device: device_from_cookie, profile: visitor_profile,
      entity_labels: labels
    )
    @context.controls = @plan.controls
    @slots = slots_for(@plan)
  end

  private

  # Runs the goal through the intent engine. Sets @goal and @engine for the
  # page; returns [intent or nil, entity labels].
  def understand(goal, catalog)
    return [ nil, {} ] unless goal

    engine = IntentEngine.new(catalog: catalog, visitor: visitor_id)
    resolution = engine.resolve(goal)
    @engine = engine_json(resolution, engine.provider)
    @goal = resolution.intent ? goal : nil
    @typed = goal
    [ resolution.intent, resolution.labels ]
  end

  def viewport_from_cookie
    cookies[:morph_viewport].presence_in(LayoutPlanner::VIEWPORTS.keys.map(&:to_s))&.to_sym || :desktop
  end

  # Touch or a mouse, as the browser last reported it; nil if it never has.
  def device_from_cookie
    cookies[:morph_device].presence_in(LayoutPlanner::DEVICES.map(&:to_s))&.to_sym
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
