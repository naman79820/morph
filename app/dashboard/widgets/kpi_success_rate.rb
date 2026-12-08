module Widgets
  # Share of decided payments that succeeded today, and the worst half hour.
  class KpiSuccessRate < Base
    declare id: "kpi_success_rate", title: "Success rate", stage: :overview,
            purpose: "Shows what share of payments succeeded",
            serves: { monitor: 1.0, investigate: 0.6, compare: 0.6, report: 0.5, resolve: 0.3 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            area: :payments,
            sizes: { compact: [ 3, 1 ], standard: [ 4, 1 ], expanded: [ 6, 2 ] }, default_size: :compact,
            urgency_boost: 0.2

    private

    def load(ctx)
      half_hours = ctx.success_rate_series(ctx.payments, 1800, min_sample: 20)
      worst = half_hours.each_with_index.select { |rate, _| rate }.min_by(&:first)
      {
        rate: DashboardContext.success_rate(ctx.payments),
        previous: DashboardContext.success_rate(ctx.payments_before),
        hourly: ctx.success_rate_series(ctx.payments, 3600, min_sample: 20),
        worst_rate: worst&.first,
        worst_at: worst && ctx.bucket_start(worst.last, 1800)
      }
    end
  end
end
