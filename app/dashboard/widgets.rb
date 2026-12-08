# Widgets are self-describing dashboard panels. Each one is a Ruby class in
# app/dashboard/widgets that declares its metadata (see Widgets::Declaration)
# and loads its own data, plus a partial in app/views/widgets.
#
# Adding a widget needs only those two files: Widgets::Registry discovers the
# class, and the layout planner reads nothing but its declaration.
module Widgets
  TASK_TYPES = %i[investigate report resolve compare monitor].freeze
  # The role a widget plays in a task flow. The layout planner orders these
  # stages into step navigation, e.g. investigate: symptom, cause, context, action.
  STAGES = %i[overview symptom cause context action summary].freeze
  SIZE_NAMES = %i[compact standard expanded].freeze
  GRID_COLUMNS = 12
  # The parts of the business a widget can belong to, in the order the
  # widget library lists them.
  AREAS = { payments: "Payments", banks: "Banks", alerts: "Alerts and actions",
            merchants: "Merchants", settlements: "Settlements" }.freeze
  # Feedback (pins, dismissals) is kept per task type. The dashboard, where
  # no goal is stated, keeps its own under this name.
  DASHBOARD = :dashboard
  FEEDBACK_SCOPES = (TASK_TYPES + [ DASHBOARD ]).freeze

  # The curated order of the full dashboard. Widgets not listed here are
  # appended alphabetically, so a new widget shows up without editing this.
  # Order also breaks ties in the planner (earlier wins), and orders the
  # widgets within each area of the widget library.
  ORDER = %w[
    kpi_gmv kpi_success_rate kpi_failed retry_recovery
    volume_timeline
    bank_health bank_hour_heatmap method_failure_rates
    alerts failure_reasons
    failed_transactions events_feed
    latency_percentiles merchant_impact top_merchants
    refund_queue merchant_detail resolution_actions
    settlement_summary settlement_batches
  ].freeze

  module_function

  # The registry of every widget declaration, in dashboard order. Memoised on
  # the module, so a code reload in development rebuilds it.
  def registry
    @registry ||= Registry.discover
  end

  def widget_class(id)
    const_get(id.to_s.camelize)
  end

  def classes
    registry.ids.map { |id| widget_class(id) }
  end

  # Instantiates every widget for a context. `size` forces one size variant
  # on all widgets (used by the ?size= preview and specs).
  def build(context, size: nil)
    classes.map { |klass| klass.new(context, size: size) }
  end
end
