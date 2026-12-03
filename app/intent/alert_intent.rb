# Turns a monitoring alert into an IntentSpec with source "inferred": the
# user did not ask for anything, the system is guessing what they will want.
# Pure: it reads only the alert's fields passed in.
#
#   task type    from the kind of metric
#   entities     the alert's bank, merchant and payment method
#   urgency      critical -> high, warning -> normal, info -> low
#   confidence   how specific the alert is: 0.5, +0.2 for a bank or merchant,
#                +0.1 for a payment method, +0.1 if critical, at most 0.9
module AlertIntent
  # Metric name fragments and the task they suggest. The first match wins;
  # anything else is something to investigate.
  TASK_BY_METRIC = { "refund" => :resolve, "settlement" => :report }.freeze
  URGENCY = { "critical" => :high, "warning" => :normal, "info" => :low }.freeze

  BASE_CONFIDENCE = 0.5
  NAMED_ENTITY_BONUS = 0.2
  METHOD_BONUS = 0.1
  CRITICAL_BONUS = 0.1
  MAX_CONFIDENCE = 0.9 # an inferred goal is never as sure as a typed one

  module_function

  # title, severity and metric are the alert's own; bank_code, merchant_code
  # and payment_method may each be nil.
  def from(title:, severity:, metric:, bank_code: nil, merchant_code: nil, payment_method: nil)
    task = TASK_BY_METRIC.find { |fragment, _| metric.to_s.include?(fragment) }&.last || :investigate
    confidence = BASE_CONFIDENCE
    confidence += NAMED_ENTITY_BONUS if bank_code || merchant_code
    confidence += METHOD_BONUS if payment_method
    confidence += CRITICAL_BONUS if severity.to_s == "critical"

    IntentSpec.new(
      task_type: task,
      entities: DashboardContext::ENTITY_KINDS.index_with { [] }.merge(
        banks: [ bank_code ].compact, merchants: [ merchant_code ].compact, payment_methods: [ payment_method ].compact
      ),
      time_range: { preset: :today, from: nil, to: nil },
      urgency: URGENCY.fetch(severity.to_s, :normal),
      confidence: confidence.clamp(0.0, MAX_CONFIDENCE).round(2),
      source: :inferred,
      goal_text: "Alert: #{title}"
    )
  end

  def from_alert(alert)
    from(title: alert.title, severity: alert.severity, metric: alert.metric, bank_code: alert.bank&.code,
         merchant_code: alert.merchant&.code, payment_method: alert.payment_method)
  end
end
