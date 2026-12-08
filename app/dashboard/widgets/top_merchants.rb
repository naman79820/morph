module Widgets
  # Merchants by successful payment value today.
  class TopMerchants < Base
    declare id: "top_merchants", title: "Top merchants", stage: :overview,
            purpose: "Ranks merchants by money paid",
            serves: { report: 0.9, monitor: 0.7, compare: 0.9, investigate: 0.2, resolve: 0.2 },
            entities: %i[merchants banks payment_methods], reads: %i[transactions merchants],
            area: :merchants, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 3 ] }

    private

    def load(ctx)
      gmv = ctx.payments.success.group(:merchant_id).sum(:amount_paise)
      counts = ctx.payments.group(:merchant_id, :status).count
      merchants = Merchant.where(id: gmv.keys).index_by(&:id)
      rows = gmv.sort_by { |_, value| -value }.first(8).map do |id, value|
        ok = counts[[ id, "success" ]].to_i
        bad = counts[[ id, "failed" ]].to_i
        { merchant: merchants[id], gmv: value, payments: ok, rate: (ok + bad).zero? ? nil : 100.0 * ok / (ok + bad) }
      end
      { rows: rows, merchant_count: gmv.size }
    end
  end
end
