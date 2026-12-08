module Widgets
  # Failed payment count today, change vs yesterday and the top reason.
  class KpiFailed < Base
    declare id: "kpi_failed", title: "Failed payments", stage: :overview,
            purpose: "Shows how many payments failed",
            serves: { investigate: 0.9, monitor: 0.9, resolve: 0.6, compare: 0.5, report: 0.3 },
            entities: %i[banks merchants payment_methods failure_reasons], reads: %i[transactions failure_reasons],
            area: :payments,
            sizes: { compact: [ 3, 1 ], standard: [ 4, 1 ], expanded: [ 6, 2 ] }, default_size: :compact,
            urgency_boost: 0.3

    private

    def load(ctx)
      failed = ctx.failed_payments
      top = failed.joins(:failure_reason).group("failure_reasons.label").order(Arel.sql("COUNT(*) DESC")).limit(1).count.first
      {
        failed: failed.count,
        previous: ctx.payments_before.failed.count,
        hourly: ctx.series(failed, 3600),
        top_reason: top&.first,
        top_reason_count: top&.last.to_i
      }
    end
  end
end
