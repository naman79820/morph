module Widgets
  # Per issuer bank: attempts, success rate, p95 latency and the worst
  # 30-minute window today. Status comes from that worst window, so a
  # recovered outage still shows.
  class BankHealth < Base
    BUCKET = 1800
    MIN_SAMPLE = 10

    declare id: "bank_health", title: "Issuer bank health", stage: :cause,
            purpose: "Shows each bank's success rate and its worst half hour",
            serves: { investigate: 0.9, monitor: 0.8, compare: 0.9, resolve: 0.6, report: 0.3 },
            entities: %i[banks payment_methods], reads: %i[transactions banks],
            area: :banks, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] }, urgency_boost: 0.4

    private

    def load(ctx)
      scope = ctx.payments
      counts = scope.group(:bank_id, :status).count
      windows = scope.where(status: %w[success failed]).group(:bank_id, Arel.sql(ctx.bucket_sql(BUCKET)), :status).count
      p95 = scope.group(:bank_id).pluck(:bank_id, Arel.sql("percentile_cont(0.95) WITHIN GROUP (ORDER BY latency_ms)")).to_h

      rows = Bank.where(id: counts.keys.map(&:first)).order(:name).map do |bank|
        ok = counts[[ bank.id, "success" ]].to_i
        bad = counts[[ bank.id, "failed" ]].to_i
        worst = worst_window(windows, bank.id)
        {
          bank: bank, attempts: ok + bad + counts[[ bank.id, "pending" ]].to_i,
          rate: (ok + bad).zero? ? nil : 100.0 * ok / (ok + bad), p95_ms: p95[bank.id],
          worst_rate: worst&.first, worst_at: worst && ctx.bucket_start(worst.last, BUCKET),
          status: status_for(worst&.first)
        }
      end
      { rows: rows.sort_by { |r| r[:worst_rate] || 100 } }
    end

    # [rate, bucket index] of the lowest-success 30-minute window with at
    # least MIN_SAMPLE decided payments (smaller samples are noise).
    def worst_window(windows, bank_id)
      buckets = windows.keys.select { |b, _, _| b == bank_id }.map { |_, i, _| i }.uniq
      buckets.filter_map do |i|
        ok = windows[[ bank_id, i, "success" ]].to_i
        bad = windows[[ bank_id, i, "failed" ]].to_i
        [ 100.0 * ok / (ok + bad), i ] if ok + bad >= MIN_SAMPLE
      end.min_by(&:first)
    end

    def status_for(worst_rate)
      return :ok if worst_rate.nil? || worst_rate >= 85
      worst_rate >= 70 ? :degraded : :down
    end
  end
end
