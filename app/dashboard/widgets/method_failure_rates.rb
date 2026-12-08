module Widgets
  # Failure rate per payment method in 30-minute buckets.
  class MethodFailureRates < Base
    BUCKET = 1800
    MIN_SAMPLE = 6 # decided payments needed before a bucket's rate is plotted

    declare id: "method_failure_rates", title: "Failure rate by method", stage: :symptom,
            purpose: "Shows the failure rate for UPI, cards and netbanking over the day",
            serves: { investigate: 0.9, monitor: 0.8, compare: 0.9, resolve: 0.4, report: 0.3 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            area: :payments, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 3, 2 ], expanded: [ 8, 3 ] }, urgency_boost: 0.3

    private

    def load(ctx)
      series = Transaction::PAYMENT_METHODS.to_h do |method|
        rates = ctx.success_rate_series(ctx.payments.where(payment_method: method), BUCKET, min_sample: MIN_SAMPLE)
        [ method, rates.map { |rate| rate && (100 - rate) } ]
      end
      peak_method, peak_values = series.max_by { |_, values| values.compact.max.to_f }
      peak_index = peak_values.index(peak_values.compact.max)
      {
        series: series,
        peak_method: peak_method,
        peak_rate: peak_values.compact.max,
        peak_at: peak_index && ctx.bucket_start(peak_index, BUCKET),
        bucket: BUCKET
      }
    end
  end
end
