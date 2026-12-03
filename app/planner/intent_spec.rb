# What the user is trying to do, in a form the layout planner can score
# against. Later the rules classifier and the LLM classifier both have to
# produce data that passes IntentSpec.from_h; today the specs are hard-coded
# (see SampleIntents).
#
#   task_type   :investigate | :report | :resolve | :compare | :monitor
#   entities    { banks: ["kaveri"], merchants: [], payment_methods: ["upi"],
#                 failure_reasons: [], transaction_refs: [] }   (codes)
#   time_range  { preset: :today | :last_hour | :yesterday | :last_7d | :custom,
#                 from: ISO 8601 or nil, to: ISO 8601 or nil }
#   urgency     :low | :normal | :high
#   confidence  0.0..1.0
#   source      :rules | :llm | :inferred, or :sample for a hand-written demo intent
#   goal_text   the goal as the user phrased it (optional)
IntentSpec = Data.define(:task_type, :entities, :time_range, :urgency, :confidence, :source, :goal_text)

class IntentSpec
  FIELDS = %w[task_type entities time_range urgency confidence source goal_text].freeze
  URGENCIES = %i[low normal high].freeze
  # :sample marks the hand-written SampleIntents, so nothing claims a
  # classifier produced them.
  SOURCES = %i[rules llm inferred sample].freeze
  TIME_PRESETS = %i[today last_hour yesterday last_7d custom].freeze
  MAX_ENTITIES_PER_KIND = 10
  MAX_GOAL_LENGTH = 300

  # Raised by from_h with every problem found, not just the first.
  class Invalid < StandardError
    attr_reader :errors

    def initialize(errors)
      @errors = errors
      super(errors.join("; "))
    end
  end

  # Builds a validated IntentSpec from a JSON-style hash (string or symbol
  # keys). Format checks only: whether a bank code exists is the caller's
  # job (EntityLabels), so this stays free of database access.
  def self.from_h(raw)
    raise Invalid, [ "intent must be a JSON object" ] unless raw.is_a?(Hash)

    data = raw.deep_stringify_keys
    errors = []
    unknown = data.keys - FIELDS
    errors << "unknown fields: #{unknown.join(', ')}" if unknown.any?

    spec = new(
      task_type: one_of(data, "task_type", Widgets::TASK_TYPES, errors),
      entities: parse_entities(data["entities"], errors),
      time_range: parse_time_range(data["time_range"], errors),
      urgency: one_of(data, "urgency", URGENCIES, errors, default: :normal),
      confidence: parse_confidence(data["confidence"], errors),
      source: one_of(data, "source", SOURCES, errors),
      goal_text: parse_goal_text(data["goal_text"], errors)
    )
    raise Invalid, errors if errors.any?
    spec
  end

  # Entity kinds that the goal actually names, e.g. [:banks, :payment_methods].
  def named_entity_kinds
    entities.select { |_, codes| codes.any? }.keys
  end

  class << self
    private

    def one_of(data, field, allowed, errors, default: nil)
      value = data[field]
      return default if value.nil? && default
      return value.to_sym if value.is_a?(String) && allowed.include?(value.to_sym)

      errors << "#{field} must be one of: #{allowed.join(', ')}"
      nil
    end

    def parse_entities(raw, errors)
      empty = DashboardContext::ENTITY_KINDS.index_with { [] }
      return empty if raw.nil?
      unless raw.is_a?(Hash)
        errors << "entities must be an object"
        return empty
      end

      unknown = raw.keys - DashboardContext::ENTITY_KINDS.map(&:to_s)
      errors << "unknown entity kinds: #{unknown.join(', ')}" if unknown.any?
      empty.to_h do |kind, _|
        codes = raw[kind.to_s] || []
        unless codes.is_a?(Array) && codes.all? { |code| code.is_a?(String) && code.present? }
          errors << "entities.#{kind} must be a list of codes"
          next [ kind, [] ]
        end
        errors << "entities.#{kind} has more than #{MAX_ENTITIES_PER_KIND} entries" if codes.size > MAX_ENTITIES_PER_KIND
        [ kind, codes.uniq ]
      end
    end

    def parse_time_range(raw, errors)
      return { preset: :today, from: nil, to: nil } if raw.nil?
      unless raw.is_a?(Hash)
        errors << "time_range must be an object"
        return nil
      end

      preset = raw["preset"].to_sym if raw["preset"].is_a?(String) && TIME_PRESETS.include?(raw["preset"].to_sym)
      errors << "time_range.preset must be one of: #{TIME_PRESETS.join(', ')}" if preset.nil?
      from, to = raw.values_at("from", "to")
      if preset == :custom
        times = [ from, to ].map { |value| parse_time(value) }
        if times.any?(&:nil?) then errors << "time_range.from and time_range.to must be ISO 8601 times for a custom range"
        elsif times[0] >= times[1] then errors << "time_range.from must be before time_range.to"
        end
      end
      { preset: preset, from: from, to: to }
    end

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError
      nil
    end

    def parse_confidence(value, errors)
      return value.to_f if value.is_a?(Numeric) && value.between?(0, 1)

      errors << "confidence must be a number from 0 to 1"
      nil
    end

    def parse_goal_text(value, errors)
      return nil if value.nil?
      return value if value.is_a?(String) && value.length <= MAX_GOAL_LENGTH

      errors << "goal_text must be text of at most #{MAX_GOAL_LENGTH} characters"
      nil
    end
  end
end
