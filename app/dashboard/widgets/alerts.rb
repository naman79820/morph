module Widgets
  # Recent monitoring alerts, open ones first.
  class Alerts < Base
    declare id: "alerts", title: "Alerts", stage: :context,
            purpose: "Lists the monitoring alerts that fired",
            serves: { investigate: 0.9, monitor: 1.0, resolve: 0.8, report: 0.2, compare: 0.2 },
            entities: %i[banks payment_methods], reads: %i[alerts banks],
            area: :alerts, dashboard: [ 4, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 3, 2 ], expanded: [ 6, 3 ] }, default_size: :expanded, urgency_boost: 0.5

    def range_label = "To now"

    private

    def load(ctx)
      scope = Alert.where(triggered_at: ..ctx.now).includes(:bank, :merchant)
      scope = scope.where(bank: Bank.where(code: ctx.entities[:banks])).or(scope.where(bank_id: nil)) if ctx.entities[:banks].present?
      alerts = scope.order(Arel.sql("CASE status WHEN 'open' THEN 0 WHEN 'acknowledged' THEN 1 ELSE 2 END"), triggered_at: :desc).limit(8)
      { alerts: alerts.to_a, open_count: scope.open.count, critical_open: scope.open.critical.count }
    end
  end
end
