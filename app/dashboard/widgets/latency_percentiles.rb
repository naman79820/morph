module Widgets
  # Median and 95th-percentile payment latency in 30-minute buckets.
  class LatencyPercentiles < Base
    BUCKET = 1800

    declare id: "latency_percentiles", title: "Latency p50 / p95", stage: :cause,
            purpose: "Shows how slow payments were over the day",
            serves: { investigate: 0.8, monitor: 0.8, compare: 0.6, resolve: 0.2, report: 0.2 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            area: :payments, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] }

    private

    def load(ctx)
      bucket = ctx.bucket_sql(BUCKET)
      rows = ctx.payments.group(Arel.sql(bucket)).pluck(
        Arel.sql(bucket),
        Arel.sql("percentile_cont(0.5) WITHIN GROUP (ORDER BY latency_ms)"),
        Arel.sql("percentile_cont(0.95) WITHIN GROUP (ORDER BY latency_ms)")
      ).to_h { |i, p50, p95| [ i, [ p50, p95 ] ] }
      p50 = Array.new(ctx.bucket_count(BUCKET)) { |i| rows[i]&.first }
      p95 = Array.new(ctx.bucket_count(BUCKET)) { |i| rows[i]&.last }
      peak_index = p95.each_with_index.select(&:first).max_by(&:first)&.last
      {
        p50: p50, p95: p95, bucket: BUCKET,
        peak_p95: peak_index && p95[peak_index], peak_at: peak_index && ctx.bucket_start(peak_index, BUCKET),
        day_p50: ctx.payments.pick(Arel.sql("percentile_cont(0.5) WITHIN GROUP (ORDER BY latency_ms)"))
      }
    end
  end
end
