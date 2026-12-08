module Widgets
  # The most recent failed payments, newest first.
  class FailedTransactions < Base
    LIMIT = 40

    declare id: "failed_transactions", title: "Failed transactions", stage: :symptom,
            purpose: "Lists the failed payments one by one",
            serves: { investigate: 1.0, resolve: 0.7, monitor: 0.5, report: 0.2, compare: 0.2 },
            entities: %i[banks merchants payment_methods failure_reasons transaction_refs],
            reads: %i[transactions failure_reasons banks merchants],
            area: :payments, dashboard: [ 12, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 8, 3 ], expanded: [ 12, 4 ] }, urgency_boost: 0.4,
            frame_sizes: %i[expanded]

    private

    def load(ctx)
      scope = ctx.failed_payments
      scope = scope.where(reference: ctx.entities[:transaction_refs]) if ctx.entities[:transaction_refs].present?
      {
        rows: scope.includes(:merchant, :bank, :failure_reason).order(occurred_at: :desc).limit(LIMIT).to_a,
        total: scope.count,
        bank_side: scope.joins(:failure_reason).where(failure_reasons: { category: "bank" }).count
      }
    end
  end
end
