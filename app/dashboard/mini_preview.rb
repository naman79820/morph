# What each card in the home page's miniatures shows: the widget's real
# title and a small excerpt of what it really shows on the dashboard today
# (its headline figure, its line, or its first few rows), loaded the same
# way the dashboard loads it, from the demo data. Nothing is made up: a
# widget whose data is empty shows only its title.
#
#   MiniPreview.all  # => { "kpi_failed" => Preview(title: "Failed payments", figure: "70", ...), ... }
#
# figure: the headline, formatted as the dashboard formats it
# series: points for a small line, scaled to 0..1 (nil where there is no value)
# rows:   up to ROWS of [label, value, share], share 0..1 for a bar or nil
#         (a card shorter than its rows simply cuts them off, as the real
#         widget scrolls)
# heat:   for the heatmap, one list of 0..1 shades per bank
class MiniPreview
  include FormatHelper

  ROWS = 8
  METHODS = { "upi" => "UPI", "card" => "Card", "netbanking" => "Netbanking" }.freeze
  Preview = Data.define(:title, :figure, :series, :rows, :heat) do
    def initialize(title:, figure: nil, series: nil, rows: [], heat: nil) = super
  end

  def self.all(context: DashboardContext.new, registry: Widgets.registry) = new(context, registry).all

  def initialize(context, registry)
    @context = context
    @registry = registry
  end

  def all
    @registry.declarations.to_h do |declaration|
      widget = Widgets.widget_class(declaration.id).new(@context)
      excerpt = widget.state == :ready ? excerpt(declaration.id, widget.locals) : {}
      [ declaration.id, Preview.new(title: declaration.title, **excerpt) ]
    end
  end

  private

  def excerpt(id, data)
    case id
    when "kpi_gmv" then { figure: inr(data[:gmv], compact: true), series: line(data[:hourly]) }
    when "kpi_success_rate" then { figure: pct(data[:rate]), series: line(data[:hourly]) }
    when "kpi_failed" then { figure: count(data[:failed]), series: line(data[:hourly]) }
    when "retry_recovery" then { figure: pct(data[:rate], digits: 0), series: line(data[:hourly]) }
    when "settlement_summary" then { figure: inr(data[:net], compact: true), rows: [ [ "Held", count(data[:by_status][:held].to_i), nil ] ] }
    when "volume_timeline" then { figure: count(data[:total]), series: line(data[:buckets].pluck(:attempts)) }
    when "method_failure_rates"
      method, values = data[:series].max_by { |_, rates| rates.compact.size } # the method with the fullest line
      { rows: [ [ METHODS.fetch(method.to_s, method.to_s), "peak #{pct(values.compact.max, digits: 0)}", nil ] ], series: line(values) }
    when "latency_percentiles" then { figure: latency(data[:peak_p95]), series: line(data[:p95]) }
    when "bank_hour_heatmap" then { heat: heat(data[:rows]) }
    when "failure_reasons" then { rows: bars(data[:rows]) { |row| [ row[:label], count(row[:count]), row[:count] ] } }
    when "top_merchants" then { rows: bars(data[:rows]) { |row| [ row[:merchant].name, inr(row[:gmv], compact: true), row[:gmv] ] } }
    when "merchant_impact" then { rows: bars(data[:rows]) { |row| [ row[:merchant].name, count(row[:failed]), row[:failed] ] } }
    when "bank_health" then { rows: data[:rows].first(ROWS).map { |row| [ row[:bank].short_name, pct(row[:rate]), nil ] } }
    when "failed_transactions"
      { rows: data[:rows].first(ROWS).map { |payment| [ "#{payment.bank.short_name} · #{METHODS.fetch(payment.payment_method, payment.payment_method)}", inr(payment.amount_paise), nil ] } }
    when "refund_queue" then { rows: data[:rows].first(ROWS).map { |refund| [ refund.merchant.name, inr(refund.amount_paise), nil ] } }
    when "settlement_batches" then { rows: data[:rows].first(ROWS).map { |batch| [ batch.merchant.name, inr(batch.gross_paise, compact: true), nil ] } }
    when "merchant_detail"
      { figure: data[:merchant].name, rows: [ [ "Payments", count(data[:payments]), nil ], [ "Success", pct(data[:rate]), nil ], [ "Refunds today", count(data[:refunds_today]), nil ] ] }
    when "alerts" then { rows: data[:alerts].first(ROWS).map { |alert| [ alert.title, alert.severity.capitalize, nil ] } }
    when "events_feed" then { rows: data[:events].first(ROWS).map { |event| [ event.title, clock(event.occurred_at), nil ] } }
    when "resolution_actions" then { rows: data[:controls].first(ROWS).map { |control| [ control[:title], nil, nil ] } }
    else {}
    end
  end

  # The first rows, each with its share of the largest for its bar.
  def bars(rows)
    picked = rows.first(ROWS).map { |row| yield row }
    top = picked.map(&:last).max.to_f
    picked.map { |label, value, amount| [ label, value, top.positive? ? (amount / top).round(3) : 0 ] }
  end

  # A series scaled to 0..1; gaps (no value in that bucket) stay nil.
  def line(values)
    present = values.compact
    return nil if present.size < 2
    low, high = present.minmax
    span = (high - low).to_f
    values.map { |value| value && (span.zero? ? 0.5 : ((value - low) / span).round(3)) }
  end

  # One row of shades per bank: each hour's failure rate against the worst.
  def heat(rows)
    worst = rows.flat_map { |row| row[:cells].filter_map { |cell| cell[:value] } }.max.to_f
    rows.map { |row| row[:cells].map { |cell| worst.positive? && cell[:value] ? (cell[:value] / worst).round(2) : 0 } }
  end
end
