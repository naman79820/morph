# Widgets are self-describing dashboard panels. Each one is a Ruby class in
# app/dashboard/widgets that declares its metadata (see Widgets::Declaration)
# and loads its own data, plus a partial in app/views/widgets.
module Widgets
  TASK_TYPES = %i[investigate report resolve compare monitor].freeze
  # The role a widget plays in a task flow. Task types order these stages
  # into step navigation (Task 2), e.g. investigate: symptom, cause, context, action.
  STAGES = %i[overview symptom cause context action summary].freeze
  SIZE_NAMES = %i[compact standard expanded].freeze
  GRID_COLUMNS = 12

  # Default dashboard order. With grid-auto-flow: dense this packs into
  # full 12-column rows at desktop width.
  ORDER = %w[
    kpi_gmv kpi_success_rate kpi_failed retry_recovery
    volume_timeline method_failure_rates alerts
    bank_health bank_hour_heatmap failure_reasons
    failed_transactions events_feed
    latency_percentiles merchant_impact top_merchants
    refund_queue merchant_detail resolution_actions
    settlement_summary settlement_batches
  ].freeze

  module_function

  def classes
    ORDER.map { |id| const_get(id.camelize) }
  end

  # Instantiates every widget for a context. `size` forces one size variant
  # on all widgets (used by the ?size= preview and specs).
  def build(context, size: nil)
    classes.map { |klass| klass.new(context, size: size) }
  end
end
