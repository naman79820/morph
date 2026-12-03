# What every widget's query runs against: the demo day, the time window and
# any entity filters. Later tasks build one from an IntentSpec; today the
# dashboard uses the defaults (the whole demo day, no filters).
class DashboardContext
  ENTITY_KINDS = %i[banks merchants payment_methods failure_reasons transaction_refs].freeze
  # What one entity of each kind is called in a sentence.
  ENTITY_NOUNS = {
    banks: "bank", merchants: "merchant", payment_methods: "payment method",
    failure_reasons: "failure reason", transaction_refs: "transaction"
  }.freeze

  attr_reader :day, :from, :to, :entities

  def initialize(day: Demo.today, entities: {})
    @day = day
    @from = day.in_time_zone
    @to = Demo.now
    @entities = entities.to_h.symbolize_keys.slice(*ENTITY_KINDS).transform_values { |v| Array(v).map(&:to_s) }
  end

  # "Now" on the demo day: the moment the synthetic data ends.
  def now = to

  # Payment attempts in the window, narrowed by the bank, merchant and
  # method entities. Failure-reason filters only make sense for failed
  # payments, so widgets about failures apply those themselves.
  def payments(from: self.from, to: self.to)
    scope = Transaction.between(from, to)
    scope = scope.for_bank_codes(entities[:banks]) if entities[:banks].present?
    scope = scope.where(merchant_id: Merchant.where(code: entities[:merchants]).select(:id)) if entities[:merchants].present?
    scope = scope.where(payment_method: entities[:payment_methods]) if entities[:payment_methods].present?
    scope
  end

  # The same clock window on the previous day, for "vs yesterday" deltas.
  def payments_yesterday
    payments(from: from - 1.day, to: to - 1.day)
  end

  def failed_payments
    scope = payments.failed
    scope = scope.with_reason_codes(entities[:failure_reasons]) if entities[:failure_reasons].present?
    scope
  end

  # SQL for the index of the time bucket a payment falls in, counted from the
  # start of the demo day. Bucketing relative to local midnight keeps hourly
  # buckets aligned to IST hours (IST is UTC+5:30).
  def bucket_sql(seconds)
    origin = Transaction.connection.quote(from.utc.to_fs(:db))
    "FLOOR(EXTRACT(EPOCH FROM (transactions.occurred_at - #{origin}::timestamp)) / #{Integer(seconds)})::integer"
  end

  def bucket_count(seconds) = ((to - from) / seconds).ceil

  def bucket_start(index, seconds) = from + (index * seconds)

  # One aggregate per bucket, zero-filled: series(scope, 600) counts,
  # series(scope, 3600, :sum, :amount_paise) sums.
  def series(scope, seconds, calc = :count, column = nil)
    grouped = scope.group(Arel.sql(bucket_sql(seconds)))
    values = column ? grouped.public_send(calc, column) : grouped.public_send(calc)
    Array.new(bucket_count(seconds)) { |i| values[i] || 0 }
  end

  # Success rate (%) per bucket, ignoring pending payments. nil where a
  # bucket has fewer than min_sample decided payments: a rate over two
  # night-time payments is noise, and would hide a real incident.
  def success_rate_series(scope, seconds, min_sample: 1)
    counts = scope.where(status: %w[success failed]).group(Arel.sql(bucket_sql(seconds)), :status).count
    Array.new(bucket_count(seconds)) do |i|
      ok = counts[[ i, "success" ]].to_i
      bad = counts[[ i, "failed" ]].to_i
      ok + bad < [ min_sample, 1 ].max ? nil : (100.0 * ok / (ok + bad))
    end
  end

  # Success rate (%) for a whole scope, ignoring pending payments.
  def self.success_rate(scope)
    counts = scope.where(status: %w[success failed]).group(:status).count
    decided = counts.values.sum
    decided.zero? ? nil : 100.0 * counts["success"].to_i / decided
  end
end
