# Which simulated controls a goal gets, in what order, and why.
#
# Part of the plan (LayoutPlan#controls). A pure function of the intent and
# the display names of its entities: no database, no clock, no randomness,
# so the same goal always offers the same controls. The Resolution actions
# widget fills each control in with live counts; the browser only copies
# the plan's choice and order onto it, as it does with widget positions.
#
# Every control is a simulation: running one changes no data and sends
# nothing, and the page says so.
#
#   score = task fit + 0.3 x entity match + urgency boost (urgent goals only)
#
# Controls scoring at least MIN_SCORE are offered, best first, up to SHOWN.
# Ties keep the order of CATALOGUE. With no goal, the dashboard offers the
# controls the open alerts call for, in DASHBOARD order.
module ControlPlanner
  # entities: the entity kinds a control can be aimed at. A goal naming one
  # of them scores the control higher and aims it there.
  CATALOGUE = {
    notify_bank: { serves: { resolve: 1.0, investigate: 0.7, monitor: 0.3 }, entities: %i[banks] },
    reroute_upi: { serves: { resolve: 0.9, investigate: 0.4 }, entities: %i[banks payment_methods] },
    review_refunds: { serves: { resolve: 0.8, investigate: 0.3, report: 0.2 }, entities: %i[merchants] },
    track_reversals: { serves: { resolve: 0.7, investigate: 0.5, report: 0.2 }, entities: %i[banks] },
    review_timeouts: { serves: { investigate: 0.6, resolve: 0.5, monitor: 0.4 }, entities: %i[payment_methods] },
    export_report: { serves: { report: 1.0, compare: 0.5 }, entities: [] },
    release_settlements: { serves: { report: 0.8, resolve: 0.5 }, entities: %i[merchants] },
    watch_metric: { serves: { monitor: 1.0, compare: 0.7, investigate: 0.2 }, entities: %i[banks payment_methods] },
    page_oncall: { serves: {}, entities: [], urgent: 1.0 }
  }.freeze
  KEYS = CATALOGUE.keys.freeze
  DASHBOARD = %i[notify_bank reroute_upi track_reversals review_refunds release_settlements review_timeouts].freeze
  ENTITY_WEIGHT = 0.3
  MIN_SCORE = 0.5
  SHOWN = 4

  TASK_WORDS = { investigate: "investigating", report: "reporting", resolve: "resolving",
                 compare: "comparing", monitor: "monitoring" }.freeze

  # { key:, reason:, score: } in the order to show them.
  Control = Data.define(:key, :reason, :score)

  module_function

  # intent         an IntentSpec, or nil for the dashboard
  # entity_labels  { banks: { "kaveri" => "Kaveri Bank" } }
  def plan(intent, entity_labels: {})
    return DASHBOARD.first(SHOWN).map { |key| Control.new(key: key, reason: "The open alerts call for this", score: nil) } if intent.nil?

    CATALOGUE.each_with_index
             .map { |(key, spec), position| [ key, spec, score(spec, intent), position ] }
             .select { |_, _, score, _| score >= MIN_SCORE }
             .sort_by { |_, _, score, position| [ -score, position ] }
             .first(SHOWN)
             .map { |key, spec, score, _| Control.new(key: key, reason: reason(spec, intent, entity_labels), score: score.round(2)) }
  end

  def score(spec, intent)
    fit = spec[:serves].fetch(intent.task_type.to_sym, 0.0)
    match = spec[:entities].any? { |kind| named(intent, kind).any? } ? 1.0 : 0.0
    urgent = intent.urgency.to_sym == :high ? spec.fetch(:urgent, 0.0) : 0.0
    fit + (ENTITY_WEIGHT * match) + urgent
  end

  def reason(spec, intent, entity_labels)
    parts = []
    parts << "Useful when #{TASK_WORDS.fetch(intent.task_type.to_sym)}" if spec[:serves].key?(intent.task_type.to_sym)
    names = spec[:entities].flat_map { |kind| named(intent, kind).map { |code| entity_labels.to_h.dig(kind, code) || code } }
    parts << "aimed at #{names.to_sentence}, named in your goal" if names.any?
    parts << "your goal is urgent" if spec[:urgent] && intent.urgency.to_sym == :high
    parts.join("; ").upcase_first
  end

  def named(intent, kind) = Array(intent.entities.to_h.transform_keys(&:to_sym)[kind])
end
