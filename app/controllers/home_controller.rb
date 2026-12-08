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

  def show
    forwarded = request.query_parameters.slice(*FORWARDED)
    return redirect_to(app_path(forwarded), status: :moved_permanently) if forwarded.any?

    @suggestions = SampleIntents::ALL.values.pluck(:goal_text)
    @token_options = EntityCatalog.from_database.options.slice(:banks, :merchants, :payment_methods, :failure_reasons)
    @scene = HeroScene.cached
    runs = current_visitor ? current_visitor.timer_runs.order(created_at: :desc).to_a : []
    @runs = runs.first(RUNS_SHOWN)
    @run_total = runs.size
    @run_summary = TimerRun.summary(runs)
  end
end
