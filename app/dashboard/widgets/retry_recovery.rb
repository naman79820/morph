module Widgets
  # Of today's failed first attempts, how many the customer retried and how
  # many of those eventually went through (within two retries).
  class RetryRecovery < Base
    declare id: "retry_recovery", title: "Retry recovery", stage: :action,
            purpose: "Shows how many failed payments went through on retry",
            serves: { resolve: 0.8, investigate: 0.5, monitor: 0.5, report: 0.3, compare: 0.4 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 2 ] }, default_size: :compact

    private

    def load(ctx)
      originals = ctx.payments.failed.where(retry_of_id: nil).pluck(:id, :payment_method).to_h
      first_retries = Transaction.where(retry_of_id: originals.keys).pluck(:id, :retry_of_id, :status)
      second_retries = Transaction.where(retry_of_id: first_retries.map(&:first)).pluck(:retry_of_id, :status)

      # Map each retry back to its original failed attempt.
      origin_of = first_retries.to_h { |id, parent, _| [ id, parent ] }
      retried = first_retries.map { |_, parent, _| parent }.uniq
      recovered = (first_retries.select { |_, _, status| status == "success" }.map { |_, parent, _| parent } +
                   second_retries.select { |_, status| status == "success" }.map { |parent, _| origin_of[parent] }).uniq

      by_method = Transaction::PAYMENT_METHODS.map do |method|
        failed = originals.count { |_, m| m == method }
        won = recovered.count { |id| originals[id] == method }
        { method: method, failed: failed, recovered: won }
      end
      { failed: originals.size, retried: retried.size, recovered: recovered.size, by_method: by_method }
    end
  end
end
