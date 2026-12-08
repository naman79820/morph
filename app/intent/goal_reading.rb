# What the rules tier makes of a goal's text: the task, the time range, the
# urgency and the banks, merchants and so on it names. Rules and the entity
# catalogue only, never the language model, so it is safe to run while
# someone is typing (GET /understand) and to show on the home page.
#
#   GoalReading.read(text, catalog:) # => { task_type:, time_range:, urgency:,
#                                    #      entities: [{ kind:, code:, label: }], confident: }
#                                    #    or nil when the rules recognise nothing
module GoalReading
  # The words the command bar shows for each part (suggest_controller.js uses the same).
  TASKS = { investigate: "Investigate", report: "Report", resolve: "Resolve", compare: "Compare", monitor: "Monitor" }.freeze
  TIMES = { today: "Today", last_hour: "Last hour", yesterday: "Yesterday", last_7d: "Last 7 days", custom: "Custom range" }.freeze
  KINDS = { banks: "Bank", merchants: "Merchant", payment_methods: "Method", failure_reasons: "Reason", transaction_refs: "Payment" }.freeze

  def self.read(text, catalog:)
    return nil if text.blank?

    result = RulesClassifier.classify(text, catalog: catalog)
    intent = result.intent
    return nil unless intent

    entities = intent.entities.flat_map do |kind, codes|
      codes.map { |code| { kind: kind, code: code, label: catalog.label(kind, code) || code } }
    end
    { task_type: intent.task_type, time_range: intent.time_range[:preset], urgency: intent.urgency,
      entities: entities, confident: result.confidence >= IntentEngine::THRESHOLD }
  end

  # The reading as the command bar's tokens: [[label, value], ...].
  def self.tokens(reading)
    return [] unless reading

    [ [ "Task", TASKS[reading[:task_type].to_sym] ], [ "Time", TIMES[reading[:time_range].to_sym] ],
      *([ [ "Urgency", "High" ] ] if reading[:urgency].to_s == "high"),
      *reading[:entities].map { |entity| [ KINDS[entity[:kind].to_sym], entity[:label] ] } ]
  end
end
