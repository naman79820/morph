module Widgets
  # Of today's failed first attempts, how many the customer retried and how
  # many of those eventually went through (within two retries), with the
  # same figure a day earlier and how the share recovered moved through the day.
  class RetryRecovery < Base
    # The running share is drawn once this many first attempts have failed;
    # before that it swings on one or two payments.
    MIN_FAILED = 5

    declare id: "retry_recovery", title: "Retry recovery", stage: :action,
            purpose: "Shows how many failed payments went through on retry",
            serves: { resolve: 0.8, investigate: 0.5, monitor: 0.5, report: 0.3, compare: 0.4 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            area: :payments,
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 2 ] }, default_size: :compact

    private

    def load(ctx)
      now = recovery(ctx.payments)
      before = recovery(ctx.payments_before)
      by_method = Transaction::PAYMENT_METHODS.map do |method|
        failed = now[:originals].count { |_, (m, _)| m == method }
        won = now[:recovered].count { |id| now[:originals][id]&.first == method }
        { method: method, failed: failed, recovered: won }
      end
      {
        failed: now[:originals].size, retried: now[:retried].size, recovered: now[:recovered].size,
        rate: share(now[:recovered].size, now[:originals].size),
        previous: share(before[:recovered].size, before[:originals].size),
        hourly: running_share(ctx, now),
        by_method: by_method
      }
    end

    # Failed first attempts in a scope, and which of them were retried and recovered.
    def recovery(scope)
      originals = scope.failed.where(retry_of_id: nil).pluck(:id, :payment_method, :occurred_at).to_h { |id, method, at| [ id, [ method, at ] ] }
      first_retries = Transaction.where(retry_of_id: originals.keys).pluck(:id, :retry_of_id, :status)
      second_retries = Transaction.where(retry_of_id: first_retries.map(&:first)).pluck(:retry_of_id, :status)

      # Map each retry back to its original failed attempt.
      origin_of = first_retries.to_h { |id, parent, _| [ id, parent ] }
      recovered = (first_retries.select { |_, _, status| status == "success" }.map { |_, parent, _| parent } +
                   second_retries.select { |_, status| status == "success" }.map { |parent, _| origin_of[parent] }).uniq
      { originals: originals, retried: first_retries.map { |_, parent, _| parent }.uniq, recovered: recovered }
    end

    # The share recovered so far, at the end of each hour of the window.
    def running_share(ctx, data)
      recovered = data[:recovered].to_set
      Array.new(ctx.bucket_count(3600)) do |hour|
        cutoff = ctx.bucket_start(hour + 1, 3600)
        so_far = data[:originals].select { |_, (_, at)| at < cutoff }.keys
        so_far.size < MIN_FAILED ? nil : share(so_far.count { |id| recovered.include?(id) }, so_far.size)
      end
    end

    def share(part, whole) = whole.zero? ? nil : 100.0 * part / whole
  end
end
