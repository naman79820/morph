# Turns a typed goal into an IntentSpec, using two tiers:
#
#   1. Rules always run first. At or above THRESHOLD their answer is used.
#   2. Below it, the language model is asked, if a key is set. Its answer is
#      used only if it validates.
#   3. With no key, a failure, a timeout, invalid output or the visitor over
#      the rate limit, the rules' best guess is used and marked low confidence.
#   4. If nothing was recognised at all, there is no intent: the caller
#      stays on the dashboard and shows the message. Never an error.
class IntentEngine
  THRESHOLD = 0.6
  LLM_CALLS_PER_MINUTE = 10 # per visitor

  # Which tier answered, as shown on screen.
  TIER_LABELS = {
    rules: "Rules", llm: "Language model", rules_low_confidence: "Rules, low confidence",
    edited: "Edited by you", inferred_alert: "Inferred from an alert",
    inferred_activity: "Inferred from your recent activity", none: "Not understood"
  }.freeze

  # intent        IntentSpec, or nil when nothing was understood
  # tier          :rules | :llm | :rules_low_confidence | :none
  # labels        display names for the intent's entity codes
  # message       what to tell the user, or nil
  # unrecognised  names in the goal that are not in the catalogue
  # cached        true when a model answer was reused
  Resolution = Data.define(:intent, :tier, :labels, :message, :unrecognised, :cached) do
    def tier_label(provider = nil)
      label = IntentEngine::TIER_LABELS.fetch(tier)
      tier == :llm && provider ? "#{label} (#{provider})" : label
    end
  end

  def self.resolve(text, **options) = new(**options).resolve(text)

  # catalog and llm can be passed in by specs; visitor identifies the
  # browser for the rate limit. Model answers and rate-limit counters live
  # in Rails.cache, which in production is shared by every server process.
  def initialize(catalog: EntityCatalog.from_database, llm: LlmClassifier.default, visitor: "anonymous", store: Rails.cache)
    @catalog = catalog
    @llm = llm
    @visitor = visitor
    @store = store
  end

  def resolve(text)
    text = text.to_s.squish.first(IntentSpec::MAX_GOAL_LENGTH)
    rules = RulesClassifier.classify(text, catalog: @catalog)
    return finish(rules.intent, :rules, rules) if rules.intent && rules.confidence >= THRESHOLD

    answer, cached = ask_model(text)
    if answer
      finish(answer.intent, :llm, rules, cached: cached)
    elsif rules.intent
      finish(rules.intent, :rules_low_confidence, rules)
    else
      finish(nil, :none, rules)
    end
  end

  # The provider's name for the tier label, or nil when no key is set.
  def provider = @llm&.adapter&.name

  private

  # Returns [answer, cached?]. The answer is remembered by the goal's
  # normalised text, so asking the same thing twice costs one call.
  def ask_model(text)
    return [ nil, false ] unless @llm

    key = "intent/#{Digest::SHA256.hexdigest(text.downcase)}"
    remembered = @store.read(key)
    return [ remembered, true ] if remembered
    return [ nil, false ] unless within_rate_limit?

    answer = @llm.classify(text, @catalog)
    @store.write(key, answer, expires_in: 1.hour) if answer
    [ answer, false ]
  end

  def within_rate_limit?
    key = "llm-calls/#{@visitor}/#{Time.current.to_i / 60}"
    count = @store.increment(key, 1, expires_in: 2.minutes) || 1
    count <= LLM_CALLS_PER_MINUTE
  end

  # Drops any code that is not in the database (a mistyped payment
  # reference, say) and words the message.
  def finish(intent, tier, rules, cached: false)
    unrecognised = rules.unrecognised.dup
    labels = {}
    if intent
      lookup = EntityLabels.lookup(intent.entities)
      labels = lookup.labels
      missing = intent.entities.to_h { |kind, codes| [ kind, codes - labels[kind].keys ] }
      unrecognised.concat(missing.values.flatten)
      intent = intent.with(entities: intent.entities.to_h { |kind, codes| [ kind, codes - missing[kind] ] })
    end
    Resolution.new(intent: intent, tier: tier, labels: labels, message: message_for(tier, unrecognised),
                   unrecognised: unrecognised.uniq, cached: cached)
  end

  def message_for(tier, unrecognised)
    parts = []
    parts << "I was not sure what you meant, so this is my best guess. Correct it below if it is wrong." if tier == :rules_low_confidence
    if tier == :none
      parts << "I could not tell what you want to do. Try naming a task and a bank or merchant, " \
               "for example “investigate failed payments at Kaveri Bank”."
    end
    if unrecognised.any?
      names = unrecognised.uniq.map { |name| "“#{name}”" }.to_sentence
      parts << "I do not know #{names}, so I left #{unrecognised.uniq.size == 1 ? 'it' : 'them'} out."
    end
    parts.join(" ").presence
  end
end
