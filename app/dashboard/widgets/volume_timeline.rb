module Widgets
  # Payment attempts over the window, with the failed ones beneath them.
  # Buckets are as fine as the window allows while keeping each one large
  # enough to read: 30 minutes for a day, 5 minutes for the last hour.
  class VolumeTimeline < Base
    BUCKETS = [ 300, 600, 900, 1800, 3600, 3 * 3600, 6 * 3600 ].freeze
    MAX_POINTS = 48

    declare id: "volume_timeline", title: "Payments over time", stage: :symptom,
            purpose: "Shows payments over the day, with failures marked",
            serves: { monitor: 1.0, investigate: 0.8, compare: 0.5, report: 0.5, resolve: 0.3 },
            entities: %i[banks merchants payment_methods], reads: %i[transactions],
            area: :payments, dashboard: [ 8, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 6, 2 ], expanded: [ 12, 3 ] }, default_size: :expanded

    def self.bucket_for(ctx) = BUCKETS.find { |seconds| ctx.bucket_count(seconds) <= MAX_POINTS } || BUCKETS.last

    private

    def load(ctx)
      bucket = self.class.bucket_for(ctx)
      counts = ctx.payments.group(Arel.sql(ctx.bucket_sql(bucket)), :status).count
      buckets = Array.new(ctx.bucket_count(bucket)) do |i|
        success = counts[[ i, "success" ]].to_i
        failed = counts[[ i, "failed" ]].to_i
        pending = counts[[ i, "pending" ]].to_i
        { at: ctx.bucket_start(i, bucket), attempts: success + failed + pending, success: success, failed: failed, pending: pending }
      end
      peak_failed = buckets.max_by { |b| b[:failed] }
      # The bucket size is a Duration: a setting, not data, so an empty
      # window still reads as empty.
      { buckets: buckets, bucket: bucket.seconds, total: buckets.sum { |b| b[:attempts] }, peak_failed: peak_failed }
    end
  end
end
