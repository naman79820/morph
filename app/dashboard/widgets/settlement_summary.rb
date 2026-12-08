module Widgets
  # The latest settlement batch (yesterday's business date, paid today):
  # gross, fees, refunds and net, plus how much is held.
  class SettlementSummary < Base
    declare id: "settlement_summary", title: "Settlement batch", stage: :summary,
            purpose: "Shows the totals for the latest payout batch",
            serves: { report: 1.0, resolve: 0.4, monitor: 0.4, compare: 0.5, investigate: 0.1 },
            entities: %i[merchants], reads: %i[settlements],
            area: :settlements, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 2 ] }

    def range_label = "Latest batch"

    private

    def load(ctx)
      business_date = ctx.day - 1
      batch = Settlement.where(business_date: business_date)
      batch = batch.where(merchant: Merchant.where(code: ctx.entities[:merchants])) if ctx.entities[:merchants].present?
      totals = batch.pick(Arel.sql("SUM(gross_paise), SUM(fees_paise), SUM(refunds_paise), SUM(net_paise)")) || []
      {
        business_date: business_date,
        gross: totals[0].to_i, fees: totals[1].to_i, refunds: totals[2].to_i, net: totals[3].to_i,
        by_status: batch.group(:status).count,
        held_net: batch.held.sum(:net_paise),
        today_gross: Settlement.where(business_date: ctx.day).sum(:gross_paise)
      }
    end
  end
end
