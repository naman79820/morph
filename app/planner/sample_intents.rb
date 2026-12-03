# Hand-written IntentSpecs that stand in for the intent engine until Task 4.
# Used by the planner specs, the planner:show rake task and docs/planner.md.
module SampleIntents
  ALL = {
    # The flagship goal from the brief.
    "investigate_failures" => {
      task_type: "investigate", goal_text: "Investigate today's failed transactions",
      time_range: { preset: "today" }, urgency: "normal", confidence: 1.0, source: "sample"
    },
    # The same investigation once an urgent alert has named the bank and method.
    "investigate_kaveri" => {
      task_type: "investigate", goal_text: "Urgent: why are Kaveri Bank UPI payments failing?",
      entities: { banks: [ "kaveri" ], payment_methods: [ "upi" ] },
      time_range: { preset: "today" }, urgency: "high", confidence: 1.0, source: "sample"
    },
    "settlement_report" => {
      task_type: "report", goal_text: "Prepare yesterday's settlement report",
      time_range: { preset: "yesterday" }, urgency: "normal", confidence: 1.0, source: "sample"
    },
    "merchant_refunds" => {
      task_type: "resolve", goal_text: "Sort out refunds for Urban Threads",
      entities: { merchants: [ "urban-threads" ] },
      time_range: { preset: "today" }, urgency: "normal", confidence: 1.0, source: "sample"
    },
    # A goal with no scripted stage order: steps come from the general rule.
    "compare_banks" => {
      task_type: "compare", goal_text: "Compare Kaveri Bank and Northbridge Bank",
      entities: { banks: %w[kaveri northbridge] },
      time_range: { preset: "today" }, urgency: "normal", confidence: 1.0, source: "sample"
    }
  }.freeze

  def self.names = ALL.keys

  def self.fetch(name)
    IntentSpec.from_h(ALL.fetch(name.to_s) { raise KeyError, "unknown sample intent #{name.inspect}; try: #{names.join(', ')}" })
  end
end
