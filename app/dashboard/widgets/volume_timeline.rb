module Widgets
  # Payment attempts per 10 minutes today, stacked by outcome.
  class VolumeTimeline < Base
    BUCKET = 600

    declare id: "volume_timeline", title: "Payments over time", stage: :symptom,
            purpose: "Shows payments over the day, with failures marked",
            serves: { monitor: 1.0, investigate: 0.8, compare: 0.5, report: 0.5, resolve: 0.3 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            sizes: { compact: [ 3, 1 ], standard: [ 6, 2 ], expanded: [ 12, 3 ] }, default_size: :expanded

    private

    def load(ctx)
      counts = ctx.payments.group(Arel.sql(ctx.bucket_sql(BUCKET)), :status).count
      buckets = Array.new(ctx.bucket_count(BUCKET)) do |i|
        { at: ctx.bucket_start(i, BUCKET), success: counts[[ i, "success" ]].to_i,
          failed: counts[[ i, "failed" ]].to_i, pending: counts[[ i, "pending" ]].to_i }
      end
      peak_failed = buckets.max_by { |b| b[:failed] }
      { buckets: buckets, total: buckets.sum { |b| b[:success] + b[:failed] + b[:pending] }, peak_failed: peak_failed }
    end
  end
end
