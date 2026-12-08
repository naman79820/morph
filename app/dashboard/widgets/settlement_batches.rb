module Widgets
  # Per-merchant settlements for the latest batch, held ones first.
  class SettlementBatches < Base
    declare id: "settlement_batches", title: "Settlements by merchant", stage: :summary,
            purpose: "Lists each merchant's payout and any that are held",
            serves: { report: 1.0, resolve: 0.5, compare: 0.6, monitor: 0.3, investigate: 0.1 },
            entities: %i[merchants], reads: %i[settlements merchants],
            area: :settlements, dashboard: [ 12, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 8, 2 ], expanded: [ 12, 3 ] }

    def range_label = "Latest batch"

    private

    def load(ctx)
      business_date = ctx.day - 1
      scope = Settlement.where(business_date: business_date).includes(:merchant)
      scope = scope.where(merchant: Merchant.where(code: ctx.entities[:merchants])) if ctx.entities[:merchants].present?
      rows = scope.to_a.sort_by { |s| [ s.held? ? 0 : 1, -s.net_paise ] }
      { rows: rows, business_date: business_date, held: rows.count(&:held?) }
    end
  end
end
