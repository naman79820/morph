# What every widget's query runs against: the demo day, the time window and
# any entity filters. The dashboard uses the defaults (the demo day so far,
# no filters); a goal narrows them through DashboardContext.for_intent.
class DashboardContext
  ENTITY_KINDS = %i[banks merchants payment_methods failure_reasons transaction_refs].freeze
  # What one entity of each kind is called in a sentence.
  ENTITY_NOUNS = {
    banks: "bank", merchants: "merchant", payment_methods: "payment method",
    failure_reasons: "failure reason", transaction_refs: "transaction"
  }.freeze

  # How each time-range preset reads in a sentence: "82 failed today".
  PERIODS = {
    today: "today", yesterday: "yesterday", last_hour: "in the last hour",
    last_7d: "in the last 7 days", custom: "in the chosen period"
  }.freeze

  attr_reader :day, :from, :to, :now, :entities, :preset

  # The context for a goal: its entities and its time range.
  def self.for_intent(intent)
    new(entities: intent.entities, time_range: intent.time_range)
  end

  # A short name for "the data a widget was loaded with". Two intents with
  # the same entities and time range share widget data, so they share a key.
  # The browser compares keys to decide which widgets need reloading.
  def self.key_for(intent)
    return "dashboard" if intent.nil?
    # No entities and today's window is exactly what the dashboard shows.
    return "dashboard" if intent.named_entity_kinds.empty? && intent.time_range[:preset].to_sym == :today
    Digest::SHA1.hexdigest([ intent.entities.sort.to_h, intent.time_range ].to_json).first(12)
  end

  def initialize(day: Demo.today, entities: {}, time_range: { preset: :today })
    @day = day
    @now = Demo.now # the moment the synthetic data ends on the demo day
    @preset = (time_range[:preset] || :today).to_sym
    @from, @to = window(time_range)
    @entities = entities.to_h.symbolize_keys.slice(*ENTITY_KINDS).transform_values { |v| Array(v).map(&:to_s) }
  end

  # "today", "yesterday", "in the last hour": the window in words.
  def period = PERIODS.fetch(preset)

  # How far back the comparison window sits, and what to call it.
  def comparison_shift = [ to - from, 1.day ].max
  def comparison = comparison_shift > 1.day ? "vs the period before" : "vs a day earlier"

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

  # The simulated controls the plan chose (ControlPlanner::Control), best
  # first. Set once the plan is made; until then, the dashboard's own.
  attr_writer :controls

  def controls = @controls || ControlPlanner.plan(nil)

  # The same window one day earlier (or one whole window earlier, for
  # windows longer than a day), for "vs a day earlier" deltas.
  def payments_before
    payments(from: from - comparison_shift, to: to - comparison_shift)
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

  def bucket_count(seconds) = [ ((to - from) / seconds).ceil, 1 ].max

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

  private

  # [from, to] for a time range. Everything is anchored on the demo day.
  def window(time_range)
    midnight = day.in_time_zone
    case preset
    when :last_hour then [ now - 1.hour, now ]
    when :yesterday then [ midnight - 1.day, midnight ]
    when :last_7d then [ midnight - 6.days, now ]
    when :custom then [ Time.zone.iso8601(time_range[:from]), Time.zone.iso8601(time_range[:to]) ]
    else [ midnight, now ]
    end
  end
end
