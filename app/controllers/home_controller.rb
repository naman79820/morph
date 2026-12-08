# The home page at /: what Morph does, the planner's layouts in miniature,
# and this visitor's own task timer results (only runs made in this browser;
# none are ever seeded or shown as examples).
#
# The dashboard used to live here. A link from then (/?goal=… or ?size=…)
# is sent on to /app with the same query, so shared workspaces still open.
class HomeController < ApplicationController
  layout "home" # no task timer here: a run is made on the dashboard

  FORWARDED = %w[goal size].freeze
  RUNS_SHOWN = 5
  SCORED = 6 # widgets in "How it works", in registry order, before they are ranked
  # What each profile does to the flagship workspace, with the planner's own counts.
  PROFILE_NOTES = {
    default: "%<widgets>d widgets in %<steps>d steps, all on one page.",
    low_vision: "%<widgets>d widgets, larger, with more space, one step at a time.",
    keyboard_only: "The same layout as Default; the interface gets larger targets and focus rings.",
    reduced_motion: "The same layout as Default; widgets cross-fade instead of travelling.",
    simplified: "%<widgets>d widgets, the cause first, one step at a time, without travel."
  }.freeze

  def show
    forwarded = request.query_parameters.slice(*FORWARDED)
    return redirect_to(app_path(forwarded), status: :moved_permanently) if forwarded.any?

    catalog = EntityCatalog.from_database
    @suggestions = SampleIntents::ALL.values.pluck(:goal_text)
    @token_options = catalog.options.slice(:banks, :merchants, :payment_methods, :failure_reasons)
    @scene = HeroScene.cached(:hero)
    @before_after = HeroScene.cached(:before_after)
    @profiles = HeroScene.cached(:profiles)
    # Each miniature card's real title and a small excerpt of what its
    # widget shows on the dashboard today.
    @previews = MiniPreview.all
    # What the rules tier really reads in each goal the hero types, and in
    # the urgent one "How it works" takes apart.
    @hero_tokens = HeroScene::GOALS.map { |name| GoalReading.tokens(GoalReading.read(HeroScene.goal_text(name), catalog: catalog)) }
    @example_goal = HeroScene.goal_text("investigate_kaveri")
    @example_tokens = GoalReading.tokens(GoalReading.read(@example_goal, catalog: catalog))
    @scores = scores
    @profile_notes = LayoutPlanner::PROFILES.map { |profile| format(PROFILE_NOTES.fetch(profile), **counts(flagship_plan(profile))) }
    @numbers = numbers
    load_runs
  end

  private

  def flagship_plan(profile = :default)
    LayoutPlanner.plan(intent: SampleIntents.fetch(HeroScene::FLAGSHIP), registry: Widgets.registry, viewport: :desktop, profile: profile)
  end

  def counts(plan) = { widgets: plan.placements.size, steps: plan.steps.size }

  # The planner's real scores for the flagship goal, for the first few
  # widgets: [[title, score], ...] in registry order.
  def scores
    plan = flagship_plan
    scored = (plan.placements + plan.parked).to_h { |entry| [ entry.widget_id, entry.score ] }
    Widgets.registry.declarations.first(SCORED).map { |declaration| [ declaration.title, scored.fetch(declaration.id) ] }
  end

  # Counted, never typed in.
  def numbers
    [ [ Widgets.registry.declarations.size, "widgets, scored for every goal" ],
      [ LayoutPlanner::PROFILES.size, "accessibility profiles" ],
      [ LayoutPlanner::DEFAULT_RULES[:budget].size, "screen sizes planned for" ],
      [ Transaction.count, "synthetic payments in the demo data" ] ]
  end

  def load_runs
    runs = current_visitor ? current_visitor.timer_runs.order(created_at: :desc).to_a : []
    @runs = runs.first(RUNS_SHOWN)
    @run_total = runs.size
    @run_summary = TimerRun.summary(runs)
  end
end
