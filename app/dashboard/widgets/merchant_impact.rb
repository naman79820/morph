module Widgets
  # Merchants hit hardest by failures today: failed count, failed value and
  # failure rate.
  class MerchantImpact < Base
    declare id: "merchant_impact", title: "Merchant impact", stage: :context,
            purpose: "Shows which merchants lost the most payments",
            serves: { investigate: 0.8, resolve: 0.8, monitor: 0.5, compare: 0.6, report: 0.3 },
            entities: %i[merchants banks payment_methods failure_reasons], reads: %i[transactions merchants],
            area: :merchants, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 3 ] }, urgency_boost: 0.2

    private

    def load(ctx)
      failed = ctx.failed_payments.group(:merchant_id)
      failed_count = failed.count
      failed_value = failed.sum(:amount_paise)
      attempts = ctx.payments.where(status: %w[success failed]).group(:merchant_id).count
      merchants = Merchant.where(id: failed_count.keys).index_by(&:id)
      rows = failed_count.sort_by { |id, count| [ -count, -failed_value[id] ] }.first(6).map do |id, count|
        { merchant: merchants[id], failed: count, value: failed_value[id], rate: 100.0 * count / attempts[id] }
      end
      { rows: rows, affected: failed_count.size }
    end
  end
end
