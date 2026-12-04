# Builds the synthetic demo dataset. Nothing here is real: banks, merchants,
# customers and payments are invented.
#
# The dataset is reproducible. Every random draw comes from one Random seeded
# with SEED, in a fixed order, so the same seed and the same demo day always
# produce identical rows (ids, references, amounts, times).
#
# The story: on the demo day, Kaveri Bank's UPI switch degrades between 11:40
# and 12:10 IST. UPI payments through Kaveri time out (UPI_BANK_TIMEOUT),
# customers retry into the same outage, some are debited anyway and get
# auto-reversal refunds. A checkout deploy at 10:15 is a red herring. The
# investigation flow later in the project has to find this from the data.
module DemoData
  class Generator
    SEED = 20_261_205
    HISTORY_DAYS = 4          # full days of history before the demo day
    DAILY_VOLUME = 1_800      # payment attempts on an average weekday

    INCIDENT_BANK = "kaveri".freeze
    INCIDENT_METHOD = "upi".freeze
    INCIDENT_REASON = "UPI_BANK_TIMEOUT".freeze
    INCIDENT_START = [ 11, 40 ].freeze # hour, minute (IST)
    INCIDENT_END = [ 12, 10 ].freeze

    # Relative share of the day's traffic in each hour, 00:00 to 23:00.
    HOURLY_WEIGHTS = [ 0.8, 0.5, 0.3, 0.3, 0.3, 0.5, 1.2, 2.5, 4.0, 5.5, 6.5, 7.5,
                       8.0, 7.5, 6.5, 6.0, 6.0, 6.5, 7.0, 7.5, 7.0, 5.5, 3.5, 1.8 ].freeze

    METHOD_WEIGHTS = { "upi" => 68, "card" => 22, "netbanking" => 10 }.freeze
    BASE_FAILURE_RATE = { "upi" => 0.035, "card" => 0.05, "netbanking" => 0.07 }.freeze
    MEDIAN_LATENCY_MS = { "upi" => 1_300, "card" => 2_100, "netbanking" => 4_200 }.freeze
    FEE_RATE = { "upi" => 0.0, "card" => 0.019, "netbanking" => 0.014 }.freeze
    TIMEOUT_MS = 30_000

    BANKS = [
      { code: "kaveri", name: "Kaveri Bank", short_name: "Kaveri", weight: 34 },
      { code: "northbridge", name: "Northbridge Bank", short_name: "Northbridge", weight: 22 },
      { code: "sahyadri", name: "Sahyadri Bank", short_name: "Sahyadri", weight: 16 },
      { code: "meridian", name: "Meridian Bank", short_name: "Meridian", weight: 14 },
      { code: "deccan", name: "Deccan Trust Bank", short_name: "Deccan Trust", weight: 12 },
      { code: "lotus", name: "Lotus Bank", short_name: "Lotus", weight: 8 }
    ].freeze

    # median_paise is the typical ticket size for the merchant.
    MERCHANTS = [
      { code: "metrohop", name: "MetroHop Tickets", category: "transport", city: "Mumbai", weight: 12, median_paise: 8_000 },
      { code: "tiffin-tales", name: "Tiffin Tales", category: "food", city: "Bengaluru", weight: 10, median_paise: 35_000 },
      { code: "harbor-grocers", name: "Harbor Grocers", category: "grocery", city: "Mumbai", weight: 9, median_paise: 120_000 },
      { code: "nimbus-recharge", name: "Nimbus Recharge", category: "telecom", city: "Noida", weight: 9, median_paise: 30_000 },
      { code: "ludo-arena", name: "Ludo Arena", category: "gaming", city: "Kolkata", weight: 8, median_paise: 20_000, risk_tier: "elevated" },
      { code: "urban-threads", name: "Urban Threads", category: "fashion", city: "Delhi", weight: 7, median_paise: 180_000 },
      { code: "saffron-kitchen", name: "Saffron Kitchen", category: "food", city: "Kochi", weight: 7, median_paise: 45_000 },
      { code: "greenleaf-pharmacy", name: "Greenleaf Pharmacy", category: "pharmacy", city: "Chennai", weight: 6, median_paise: 60_000, risk_tier: "low" },
      { code: "voltline", name: "Voltline Utilities", category: "utilities", city: "Ahmedabad", weight: 6, median_paise: 150_000, risk_tier: "low" },
      { code: "pixel-bazaar", name: "Pixel Bazaar", category: "electronics", city: "Hyderabad", weight: 5, median_paise: 900_000 },
      { code: "fitfuel", name: "FitFuel", category: "food", city: "Gurugram", weight: 5, median_paise: 40_000 },
      { code: "skyline-travels", name: "Skyline Travels", category: "travel", city: "Pune", weight: 4, median_paise: 450_000 },
      { code: "swift-couriers", name: "Swift Couriers", category: "logistics", city: "Delhi", weight: 4, median_paise: 25_000 },
      { code: "byteforge", name: "Byteforge Cloud", category: "saas", city: "Bengaluru", weight: 3, median_paise: 250_000, risk_tier: "low" },
      { code: "booknest", name: "BookNest", category: "education", city: "Jaipur", weight: 3, median_paise: 300_000 },
      { code: "quickfix", name: "QuickFix Home Services", category: "services", city: "Lucknow", weight: 3, median_paise: 90_000 }
    ].freeze

    FAILURE_REASONS = [
      { code: "UPI_BANK_TIMEOUT", label: "Issuer bank did not respond", category: "bank", retryable: true },
      { code: "UPI_PIN_INCORRECT", label: "Incorrect UPI PIN", category: "customer", retryable: true },
      { code: "UPI_DAILY_LIMIT", label: "UPI daily limit exceeded", category: "customer", retryable: false },
      { code: "INSUFFICIENT_FUNDS", label: "Insufficient funds", category: "customer", retryable: false },
      { code: "CARD_DECLINED_ISSUER", label: "Declined by card issuer", category: "bank", retryable: false },
      { code: "CARD_3DS_FAILED", label: "3-D Secure authentication failed", category: "customer", retryable: true },
      { code: "CARD_EXPIRED", label: "Card expired", category: "customer", retryable: false },
      { code: "NB_SESSION_TIMEOUT", label: "Netbanking session timed out", category: "customer", retryable: true },
      { code: "NB_BANK_DOWNTIME", label: "Netbanking unavailable at bank", category: "bank", retryable: true },
      { code: "GATEWAY_ERROR", label: "Gateway processing error", category: "network", retryable: true },
      { code: "RISK_BLOCKED", label: "Blocked by risk rules", category: "merchant", retryable: false }
    ].freeze

    # Which reasons appear for an ordinary (non-incident) failure, per method.
    REASON_MIX = {
      "upi" => { "UPI_PIN_INCORRECT" => 32, "INSUFFICIENT_FUNDS" => 28, "UPI_DAILY_LIMIT" => 12,
                 "UPI_BANK_TIMEOUT" => 12, "GATEWAY_ERROR" => 8, "RISK_BLOCKED" => 8 },
      "card" => { "CARD_DECLINED_ISSUER" => 35, "CARD_3DS_FAILED" => 25, "INSUFFICIENT_FUNDS" => 20,
                  "CARD_EXPIRED" => 8, "GATEWAY_ERROR" => 6, "RISK_BLOCKED" => 6 },
      "netbanking" => { "NB_SESSION_TIMEOUT" => 45, "INSUFFICIENT_FUNDS" => 20, "NB_BANK_DOWNTIME" => 15,
                        "GATEWAY_ERROR" => 10, "RISK_BLOCKED" => 10 }
    }.freeze

    CUSTOMER_REFUND_REASONS = [ "Order cancelled", "Item not as described", "Duplicate payment",
                                "Service not delivered", "Wrong size" ].freeze
    HELD_MERCHANTS = {
      "urban-threads" => "Risk review: refund ratio above 4%",
      "ludo-arena" => "Chargeback reserve top-up pending"
    }.freeze

    # The window where Kaveri Bank UPI payments time out, on a given day.
    def self.incident_window(day)
      start = day.in_time_zone.change(hour: INCIDENT_START[0], min: INCIDENT_START[1])
      start...day.in_time_zone.change(hour: INCIDENT_END[0], min: INCIDENT_END[1])
    end

    attr_reader :day

    def initialize(day: nil, seed: SEED)
      @day = day || ENV["DEMO_DAY"].presence&.then { |value| Date.parse(value) } || Time.zone.today
      @rng = Random.new(seed)
      @now = @day.in_time_zone.change(hour: Demo::CUTOFF_HOUR)
    end

    # Replaces all demo data. Returns row counts for the seed log.
    def run!
      ActiveRecord::Base.transaction do
        wipe!
        create_reference_data
        build_attempts
        build_refunds
        build_settlements
        insert_rows
        create_alerts_and_events
      end
      {
        demo_day: day, transactions: @attempts.size, refunds: @refunds.size,
        settlements: @settlements.size, alerts: Alert.count, events: Event.count
      }
    end

    # True when the database does not hold the demo data for this day:
    # it is empty, or it was seeded for a different demo day.
    def self.needed?(day)
      !Transaction.exists? || Demo.today != day
    end

    def self.wipe!
      ActiveRecord::Base.connection.execute(<<~SQL)
        TRUNCATE refunds, transactions, settlements, alerts, events,
                 merchants, banks, failure_reasons RESTART IDENTITY CASCADE
      SQL
    end

    private

    attr_reader :rng

    def wipe! = self.class.wipe!

    def days
      (day - HISTORY_DAYS..day).to_a
    end

    def create_reference_data
      @banks = BANKS.to_h { |b| [ b[:code], Bank.create!(b.except(:weight)) ] }
      @merchants = MERCHANTS.to_h do |m|
        [ m[:code], Merchant.create!(m.slice(:code, :name, :category, :city).merge(risk_tier: m[:risk_tier] || "standard")) ]
      end
      @reasons = FAILURE_REASONS.to_h { |r| [ r[:code], FailureReason.create!(r) ] }
      @bank_weights = BANKS.to_h { |b| [ b[:code], b[:weight] ] }
      @merchant_weights = MERCHANTS.to_h { |m| [ m[:code], m[:weight] ] }
      @merchant_median = MERCHANTS.to_h { |m| [ m[:code], m[:median_paise] ] }
    end

    # ---- Payment attempts -------------------------------------------------

    def build_attempts
      @attempts = []
      hourly_total = HOURLY_WEIGHTS.sum
      days.each do |date|
        volume = DAILY_VOLUME * weekday_factor(date) * (0.95 + (0.1 * rng.rand))
        last_hour = date == day ? Demo::CUTOFF_HOUR : 24
        (0...last_hour).each do |hour|
          count = (volume * HOURLY_WEIGHTS[hour] / hourly_total * (0.9 + (0.2 * rng.rand))).round
          count.times { add_attempt(date.in_time_zone.change(hour: hour) + rng.rand(3600), new_payment) }
        end
      end
      # Ids follow time order, so a retry always has a larger id than its parent.
      @attempts.sort_by! { |a| [ a[:occurred_at], a[:seq] ] }
      @attempts.each.with_index(1) do |a, id|
        a[:id] = id
        a[:reference] = format("PAY-%s-%06d", a[:occurred_at].strftime("%Y%m%d"), id)
      end
    end

    def weekday_factor(date)
      { 0 => 0.85, 6 => 0.95 }.fetch(date.wday, 1.0)
    end

    # The customer, merchant, bank, method and amount of one purchase.
    def new_payment
      merchant = pick(@merchant_weights)
      {
        merchant: merchant,
        bank: pick(@bank_weights),
        method: pick(METHOD_WEIGHTS),
        customer_ref: format("cus_%05d", rng.rand(4_000)),
        amount_paise: amount_for(merchant)
      }
    end

    # Records one attempt, then possibly a customer retry of it.
    def add_attempt(at, payment, parent: nil, depth: 0)
      status, reason, latency = outcome(payment, at)
      attempt = payment.merge(occurred_at: at, status: status, reason: reason, latency_ms: latency,
                              parent: parent, seq: @attempts.size)
      @attempts << attempt
      return unless status == "failed" && depth < 2 && rng.rand < retry_probability(reason)

      retry_at = at + 40 + rng.rand(260)
      add_attempt(retry_at, payment, parent: attempt, depth: depth + 1) if retry_at < @now
    end

    def retry_probability(reason)
      return 0.75 if reason == INCIDENT_REASON
      @reasons.fetch(reason).retryable ? 0.5 : 0.15
    end

    # Decides success/failure, failure reason and latency for an attempt.
    def outcome(payment, at)
      method = payment[:method]
      incident_rate = incident_failure_rate(payment, at)
      if incident_rate && rng.rand < incident_rate
        return [ "failed", INCIDENT_REASON, TIMEOUT_MS + rng.rand(1_500) ]
      end

      if rng.rand < BASE_FAILURE_RATE[method] * degradation_factor(payment, at)
        reason = pick(REASON_MIX[method])
        latency = reason == INCIDENT_REASON ? TIMEOUT_MS + rng.rand(1_500) : (latency_for(method) * 0.6).round
        return [ "failed", reason, latency ]
      end

      # Payments that get through the degraded switch are slow.
      slowdown = incident_rate ? 4 : 1
      [ settled_or_pending(at), nil, (latency_for(method) * slowdown).round ]
    end

    # Kaveri UPI failure probability during the incident (with a short ramp
    # up and recovery tail). nil means the incident does not apply.
    def incident_failure_rate(payment, at)
      return unless payment[:bank] == INCIDENT_BANK && payment[:method] == INCIDENT_METHOD

      window = self.class.incident_window(day)
      if window.cover?(at) then 0.75
      elsif (window.begin - 6.minutes...window.begin).cover?(at) then 0.2
      elsif (window.end...window.end + 6.minutes).cover?(at) then 0.12
      end
    end

    # Smaller, already-resolved degradations on earlier days, so the alert
    # history and heatmap are not empty apart from the incident.
    def degradation_factor(payment, at)
      if payment[:bank] == "meridian" && payment[:method] == "card" && at.to_date == day - 1 && (14...16).cover?(at.hour)
        6.0
      elsif payment[:method] == "netbanking" && at.to_date == day - 3 && (19...21).cover?(at.hour)
        3.5
      else
        1.0
      end
    end

    def settled_or_pending(at)
      at > @now - 15.minutes && rng.rand < 0.35 ? "pending" : "success"
    end

    def latency_for(method)
      (MEDIAN_LATENCY_MS[method] * Math.exp(0.35 * normal)).round
    end

    def amount_for(merchant)
      rupees = (@merchant_median[merchant] / 100.0 * Math.exp(0.7 * normal)).round
      [ rupees, 10 ].max * 100
    end

    # ---- Refunds -------------------------------------------------------------

    def build_refunds
      @refunds = []
      @attempts.each do |a|
        if a[:status] == "success" && rng.rand < customer_refund_probability(a)
          add_customer_refund(a)
        elsif a[:status] == "failed" && a[:reason] == INCIDENT_REASON && rng.rand < 0.45
          add_auto_reversal(a)
        end
      end
      @refunds.sort_by! { |r| r[:requested_at] }
      @refunds.each.with_index(1) { |r, id| r[:id] = id }
    end

    # Urban Threads has a refund surge on the demo day (a bad batch of sizes).
    def customer_refund_probability(attempt)
      return 0.012 unless attempt[:merchant] == "urban-threads"
      attempt[:occurred_at].to_date == day ? 0.18 : 0.035
    end

    def add_customer_refund(attempt)
      same_day = attempt[:occurred_at].to_date == day
      requested = attempt[:occurred_at] + (same_day ? 600 + rng.rand(3 * 3600) : 1800 + rng.rand(30 * 3600))
      return if requested > @now

      amount = rng.rand < 0.7 ? attempt[:amount_paise] : [ (attempt[:amount_paise] * (0.3 + (0.6 * rng.rand))).round(-2), 100 ].max
      reason = attempt[:merchant] == "urban-threads" && rng.rand < 0.6 ? "Wrong size" : CUSTOMER_REFUND_REASONS[rng.rand(4)]
      age = @now - requested
      status, processed = if age > 24.hours
        [ rng.rand < 0.03 ? "failed" : "completed", [ requested + (4 + rng.rand(16)).hours, @now ].min ]
      elsif age > 3.hours then [ "processing", nil ]
      else [ "pending", nil ]
      end
      @refunds << { attempt: attempt, kind: "customer", amount_paise: amount, reason: reason,
                    requested_at: requested, status: status, processed_at: processed }
    end

    # The customer was debited although the payment failed; the system
    # raises a reversal that the issuer bank must confirm (usually T+1).
    def add_auto_reversal(attempt)
      requested = attempt[:occurred_at] + 120 + rng.rand(240)
      return if requested > @now

      age = @now - requested
      status, processed = if age > 24.hours then [ "completed", requested + 20.hours ]
      elsif age > 2.hours then [ "processing", nil ]
      else [ "pending", nil ]
      end
      @refunds << { attempt: attempt, kind: "auto_reversal", amount_paise: attempt[:amount_paise],
                    reason: "Debited but payment failed (issuer timeout)",
                    requested_at: requested, status: status, processed_at: processed }
    end

    # ---- Settlements ---------------------------------------------------------

    # One settlement per merchant per business date. gross - fees - completed
    # customer refunds requested that day = net. Paid out T+1 at 10:30.
    def build_settlements
      @settlements = []
      successes = @attempts.select { |a| a[:status] == "success" }.group_by { |a| [ a[:merchant], a[:occurred_at].to_date ] }
      refunds = @refunds.select { |r| r[:kind] == "customer" && r[:status] == "completed" }
                        .group_by { |r| [ r[:attempt][:merchant], r[:requested_at].to_date ] }
      days.each do |date|
        MERCHANTS.each do |m|
          attempts = successes[[ m[:code], date ]] || []
          next if attempts.empty?

          @settlements << settlement_for(m[:code], date, attempts, refunds[[ m[:code], date ]] || [])
        end
      end
      @settlements.each.with_index(1) do |s, id|
        s[:id] = id
        s[:attempts].each { |a| a[:settlement_id] = id }
      end
    end

    def settlement_for(merchant, date, attempts, refunds)
      gross = attempts.sum { |a| a[:amount_paise] }
      fees = attempts.sum { |a| (a[:amount_paise] * FEE_RATE[a[:method]]).round }
      refunded = refunds.sum { |r| r[:amount_paise] }
      status, hold_reason = if date == day then [ "scheduled", nil ]
      elsif date == day - 1 && HELD_MERCHANTS.key?(merchant) then [ "held", HELD_MERCHANTS[merchant] ]
      else [ "settled", nil ]
      end
      settled = status == "settled"
      {
        merchant: merchant, business_date: date, gross_paise: gross, fees_paise: fees,
        refunds_paise: refunded, net_paise: gross - fees - refunded, status: status, hold_reason: hold_reason,
        utr: settled ? format("UTR%012d", rng.rand(10**12)) : nil,
        settled_at: settled ? (date + 1).in_time_zone.change(hour: 10, min: 30) : nil,
        attempts: attempts
      }
    end

    # ---- Insert ---------------------------------------------------------------

    def insert_rows
      Settlement.insert_all!(@settlements.map do |s|
        s.slice(:id, :business_date, :gross_paise, :fees_paise, :refunds_paise, :net_paise,
                :status, :hold_reason, :utr, :settled_at).merge(merchant_id: @merchants[s[:merchant]].id)
      end)
      @attempts.each_slice(2_000) { |slice| Transaction.insert_all!(slice.map { |a| transaction_row(a) }) }
      Refund.insert_all!(@refunds.map { |r| refund_row(r) }) if @refunds.any?
      %w[transactions settlements refunds].each { |t| ActiveRecord::Base.connection.reset_pk_sequence!(t) }
    end

    def transaction_row(a)
      {
        id: a[:id], reference: a[:reference], merchant_id: @merchants[a[:merchant]].id,
        bank_id: @banks[a[:bank]].id, payment_method: a[:method], status: a[:status],
        failure_reason_id: a[:reason] && @reasons[a[:reason]].id, amount_paise: a[:amount_paise],
        latency_ms: a[:latency_ms], customer_ref: a[:customer_ref], retry_of_id: a[:parent]&.dig(:id),
        settlement_id: a[:settlement_id], occurred_at: a[:occurred_at]
      }
    end

    def refund_row(r)
      {
        id: r[:id], payment_id: r[:attempt][:id], merchant_id: @merchants[r[:attempt][:merchant]].id,
        amount_paise: r[:amount_paise], status: r[:status], kind: r[:kind], reason: r[:reason],
        requested_at: r[:requested_at], processed_at: r[:processed_at]
      }
    end

    # ---- Alerts and events ------------------------------------------------------

    # Alert "observed" values are measured from the generated attempts, not typed in.
    def create_alerts_and_events
      window = self.class.incident_window(day)
      kaveri_upi = attempts_in(window.begin - 4.minutes, window.begin + 6.minutes) { |a| a[:bank] == INCIDENT_BANK && a[:method] == "upi" }
      upi = attempts_in(window.begin, window.begin + 10.minutes) { |a| a[:method] == "upi" }
      meridian = attempts_in((day - 1).in_time_zone.change(hour: 14), (day - 1).in_time_zone.change(hour: 16)) { |a| a[:bank] == "meridian" && a[:method] == "card" }
      nb = attempts_in((day - 3).in_time_zone.change(hour: 19), (day - 3).in_time_zone.change(hour: 21)) { |a| a[:method] == "netbanking" }
      urban_refunds = @refunds.select { |r| r[:kind] == "customer" && r[:attempt][:merchant] == "urban-threads" && r[:requested_at].to_date == day }

      at = ->(hour, min = 0, date = day) { date.in_time_zone.change(hour: hour, min: min) }
      kaveri = @banks.fetch(INCIDENT_BANK)

      Alert.create!(title: "Kaveri Bank UPI success rate below 85%", severity: "critical", metric: "upi_success_rate",
                    threshold: 85, observed: success_rate(kaveri_upi), bank: kaveri, payment_method: "upi",
                    status: "open", triggered_at: window.begin + 6.minutes)
      Alert.create!(title: "UPI p95 latency above 10 s", severity: "warning", metric: "upi_p95_latency_ms",
                    threshold: 10_000, observed: percentile(upi.map { |a| a[:latency_ms] }, 0.95), payment_method: "upi",
                    status: "open", triggered_at: window.begin + 11.minutes)
      Alert.create!(title: "Settlements held for #{HELD_MERCHANTS.size} merchants", severity: "info", metric: "held_settlements",
                    threshold: 0, observed: HELD_MERCHANTS.size, status: "acknowledged", triggered_at: at.call(10, 30))
      # Fires when the fifth Urban Threads refund request of the day arrives.
      if urban_refunds.size >= 5
        Alert.create!(title: "Refund requests elevated: Urban Threads", severity: "warning", metric: "refund_requests_today",
                      threshold: 5, observed: urban_refunds.size, merchant: @merchants["urban-threads"],
                      status: "acknowledged", triggered_at: urban_refunds[4][:requested_at])
      end
      Alert.create!(title: "Meridian Bank card declines elevated", severity: "warning", metric: "card_success_rate",
                    threshold: 92, observed: success_rate(meridian), bank: @banks["meridian"], payment_method: "card",
                    status: "resolved", triggered_at: at.call(14, 20, day - 1), resolved_at: at.call(16, 5, day - 1))
      Alert.create!(title: "Netbanking success rate below 90%", severity: "warning", metric: "netbanking_success_rate",
                    threshold: 90, observed: success_rate(nb), payment_method: "netbanking",
                    status: "resolved", triggered_at: at.call(19, 25, day - 3), resolved_at: at.call(21, 10, day - 3))

      [
        [ "deploy", "Release pipeline", "checkout-api v4.17.2 deployed", "Bug fixes for saved addresses.", nil, at.call(16, 0, day - 2) ],
        [ "bank_status", "Bank status feed", "Meridian Bank: card authorisation degraded", nil, "meridian", at.call(14, 5, day - 1) ],
        [ "bank_status", "Bank status feed", "Meridian Bank: card authorisation recovered", nil, "meridian", at.call(16, 0, day - 1) ],
        [ "config", "Config service", "UPI collect-request expiry changed from 5 to 3 minutes", nil, nil, at.call(9, 30) ],
        [ "deploy", "Release pipeline", "checkout-api v4.18.0 deployed", "Saved-card UI enabled for 5% of card traffic.", nil, at.call(10, 15) ],
        [ "note", "Settlements team", "Settlement batch for #{(day - 1).strftime('%-d %b')} released", "#{HELD_MERCHANTS.size} merchants held for review.", nil, at.call(10, 30) ],
        [ "bank_status", "Bank status feed", "Kaveri Bank: unscheduled UPI switch maintenance", "Notice published by the bank at 11:58.", INCIDENT_BANK, window.begin - 8.minutes ],
        [ "alert", "Monitoring", "Alert: Kaveri Bank UPI success rate below 85%", nil, INCIDENT_BANK, window.begin + 6.minutes ],
        [ "alert", "Monitoring", "Alert: UPI p95 latency above 10 s", nil, nil, window.begin + 11.minutes ],
        [ "bank_status", "Bank status feed", "Kaveri Bank: UPI switch restored", nil, INCIDENT_BANK, window.end + 4.minutes ],
        [ "deploy", "Release pipeline", "risk-engine rules v212 deployed", "Velocity rule tuned for gaming merchants.", nil, at.call(13, 20) ]
      ].each do |kind, source, title, body, bank, occurred_at|
        Event.create!(kind: kind, source: source, title: title, body: body, bank: bank && @banks[bank], occurred_at: occurred_at)
      end
    end

    def attempts_in(from, to, &filter)
      @attempts.select { |a| a[:occurred_at] >= from && a[:occurred_at] < to && filter.call(a) }
    end

    def success_rate(attempts)
      decided = attempts.reject { |a| a[:status] == "pending" }
      return 0 if decided.empty?
      (100.0 * decided.count { |a| a[:status] == "success" } / decided.size).round(1)
    end

    def percentile(values, fraction)
      return 0 if values.empty?
      values.sort[((values.size - 1) * fraction).round]
    end

    # ---- Random helpers ----------------------------------------------------------

    # Weighted choice from { key => weight }. Iteration order is the hash's
    # insertion order, so results are reproducible.
    def pick(weights)
      target = rng.rand * weights.values.sum
      weights.each do |key, weight|
        target -= weight
        return key if target < 0
      end
      weights.keys.last
    end

    # Standard normal draw (Box-Muller).
    def normal
      Math.sqrt(-2 * Math.log(1 - rng.rand)) * Math.cos(2 * Math::PI * rng.rand)
    end
  end
end
