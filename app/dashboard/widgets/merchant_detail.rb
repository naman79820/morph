module Widgets
  # One merchant at a glance. The merchant comes from the context's entities;
  # on the static dashboard it is the merchant with most refund requests today.
  class MerchantDetail < Base
    declare id: "merchant_detail", title: "Merchant detail", stage: :summary,
            purpose: "Shows one merchant's payments, refunds and last payout",
            serves: { resolve: 0.9, report: 0.6, investigate: 0.4, compare: 0.5, monitor: 0.3 },
            entities: %i[merchants], reads: %i[merchants transactions refunds settlements],
            area: :merchants, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] }

    private

    def load(ctx)
      merchant = focus_merchant(ctx)
      return { merchant: nil } unless merchant

      payments = Transaction.between(ctx.from, ctx.to).where(merchant: merchant)
      refunds_today = merchant.refunds.where(requested_at: ctx.from...ctx.to)
      {
        merchant: merchant,
        gmv: payments.success.sum(:amount_paise),
        payments: payments.success.count,
        rate: DashboardContext.success_rate(payments),
        refunds_today: refunds_today.count,
        refunds_today_amount: refunds_today.sum(:amount_paise),
        refund_ratio: payments.success.count.zero? ? nil : 100.0 * refunds_today.count / payments.success.count,
        open_refunds: merchant.refunds.unresolved.count,
        last_settlement: merchant.settlements.where(business_date: ...ctx.day).order(:business_date).last,
        recent_refunds: refunds_today.order(requested_at: :desc).limit(5).to_a,
        chosen_by: ctx.entities[:merchants].present? ? :entity : :most_refunds
      }
    end

    def focus_merchant(ctx)
      if ctx.entities[:merchants].present?
        Merchant.find_by(code: ctx.entities[:merchants].first)
      else
        id = Refund.where(requested_at: ctx.from...ctx.to).group(:merchant_id).order(Arel.sql("COUNT(*) DESC")).limit(1).count.keys.first
        Merchant.find_by(id: id) || Merchant.order(:name).first
      end
    end
  end
end
