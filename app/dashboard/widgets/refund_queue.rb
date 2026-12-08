module Widgets
  # Refunds that are not finished yet, oldest first.
  class RefundQueue < Base
    declare id: "refund_queue", title: "Refund queue", stage: :action,
            purpose: "Lists refunds that are still waiting",
            serves: { resolve: 1.0, investigate: 0.4, monitor: 0.5, report: 0.4, compare: 0.2 },
            entities: %i[merchants], reads: %i[refunds merchants transactions],
            area: :merchants, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] }

    def range_label = "Open now"

    private

    def load(ctx)
      scope = Refund.unresolved.where(requested_at: ..ctx.now)
      scope = scope.where(merchant: Merchant.where(code: ctx.entities[:merchants])) if ctx.entities[:merchants].present?
      {
        rows: scope.includes(:merchant, payment: :bank).order(:requested_at).limit(15).to_a,
        count: scope.count,
        amount: scope.sum(:amount_paise),
        by_kind: scope.group(:kind).count,
        now: ctx.now
      }
    end
  end
end
