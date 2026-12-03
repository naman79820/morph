module Widgets
  # Successful payment value today vs the same clock window yesterday.
  class KpiGmv < Base
    declare id: "kpi_gmv", title: "Volume today", stage: :overview,
            purpose: "Shows how much money was paid today",
            serves: { monitor: 1.0, report: 0.8, compare: 0.7, investigate: 0.2, resolve: 0.1 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 1 ], expanded: [ 6, 2 ] }, default_size: :compact

    private

    def load(ctx)
      paid = ctx.payments.success
      {
        gmv: paid.sum(:amount_paise),
        payments: paid.count,
        previous: ctx.payments_yesterday.success.sum(:amount_paise),
        hourly: ctx.series(paid, 3600, :sum, :amount_paise),
        by_method: paid.group(:payment_method).sum(:amount_paise)
      }
    end
  end
end
