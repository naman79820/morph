# The first tier of the intent engine: plain rules, no network, no database.
# It reads a typed goal and returns an IntentSpec with an honest confidence.
# A pure function of the text and the catalogue of known names.
#
#   task type   a keyword vote: strong cues count 2, weak cues count 1
#   entities    looked up in the catalogue, longest phrase first; never invented
#   time range  a few fixed phrases; otherwise today
#   urgency     high if the goal uses an urgent word
#   confidence  how sure of the task + what was recognised - doubts
#
# Words are compared by stem ("failing" = "failed") and, for words of five
# letters or more, one typo is forgiven ("faild" = "failed").
class RulesClassifier
  # Strong cues name the task outright; weak cues only hint at it.
  CUES = {
    investigate: { strong: [ "investigate", "why", "root cause", "what happened", "outage" ],
                   weak: [ "failed", "failures", "errors", "timeouts", "spike", "down" ] },
    report: { strong: [ "report", "summary", "reconcile", "statement" ],
              weak: [ "settlement", "payout", "export" ] },
    resolve: { strong: [ "refund", "fix", "resolve", "sort out", "reverse" ],
               weak: [ "release", "clear", "retry" ] },
    compare: { strong: [ "compare", "versus", "vs", "difference between" ],
               weak: [ "against" ] },
    monitor: { strong: [ "monitor", "watch", "keep an eye on", "overview" ],
               weak: [ "status", "health" ] }
  }.freeze
  STRONG = 2
  WEAK = 1

  URGENT_WORDS = %w[urgent asap immediately critical outage emergency].freeze

  # Checked in this order; the first phrase found wins.
  TIME_PHRASES = {
    last_hour: [ "last hour", "past hour" ],
    last_7d: [ "last 7 days", "past 7 days", "this week", "last week", "past week" ],
    yesterday: [ "yesterday" ],
    today: [ "today" ]
  }.freeze

  # Words before "bank" (or after "merchant") that are not a name.
  NOT_A_NAME = %w[the a an my our this that which each every per by any all one other issuer issuing
                  of at for from in on to and or with same].freeze
  REFERENCE = /\bPAY-\d{8}-\d{6}\b/i

  # Confidence parts, see #confidence.
  BASE = { strong: 0.6, weak: 0.4, none: 0.2 }.freeze
  ENTITY_BONUS = 0.2
  TIME_BONUS = 0.1
  CLOSE_CALL_PENALTY = 0.2
  TYPO_PENALTY = 0.1
  UNKNOWN_NAME_PENALTY = 0.1
  MAX_CONFIDENCE = 0.95 # rules never claim to be certain

  # intent is nil when nothing in the goal was recognised at all.
  Result = Data.define(:intent, :confidence, :unrecognised, :typos_fixed)

  def self.classify(text, catalog:) = new(text, catalog).classify

  def initialize(text, catalog)
    @text = text.to_s
    @catalog = catalog
    @references = @text.scan(REFERENCE).map(&:upcase).uniq
    # Words in lower case without possessives or punctuation, plus the
    # original spelling of each for messages.
    @originals = @text.gsub(REFERENCE, " ").gsub(/['’]s\b/, "").scan(/[A-Za-z0-9]+/)
    @words = @originals.map(&:downcase)
    @used = Array.new(@words.size, false) # words taken by an entity match
    @typos_fixed = false
  end

  def classify
    entities = find_entities
    votes, cue_strength = vote(entities)
    time_preset = find_time
    unrecognised = unrecognised_names
    return Result.new(intent: nil, confidence: 0.0, unrecognised: unrecognised, typos_fixed: @typos_fixed) if nothing_found?(votes, entities)

    ranked = votes.sort_by { |task, points| [ -points, CUES.keys.index(task) ] }
    task = cue_strength == :none ? :monitor : ranked.first.first
    # A close call needs a real rival: a second task type that also got
    # votes and is level or one point behind.
    close_call = ranked[1][1].positive? && ranked[0][1] - ranked[1][1] <= 1
    score = confidence(cue_strength, entities, time_preset, close_call, unrecognised)

    intent = IntentSpec.new(
      task_type: task, entities: entities, time_range: { preset: time_preset || :today, from: nil, to: nil },
      urgency: urgent? ? :high : :normal, confidence: score, source: :rules, goal_text: @text.strip
    )
    Result.new(intent: intent, confidence: score, unrecognised: unrecognised, typos_fixed: @typos_fixed)
  end

  private

  # ---- Task type ---------------------------------------------------------------

  # Returns [{ task => points }, :strong | :weak | :none].
  def vote(entities)
    strength = :none
    votes = CUES.to_h do |task, cues|
      strong = cues[:strong].count { |cue| mentions?(cue) }
      weak = cues[:weak].count { |cue| mentions?(cue) }
      strength = :strong if strong.positive?
      strength = :weak if weak.positive? && strength == :none
      [ task, (strong * STRONG) + (weak * WEAK) ]
    end
    # Naming two banks or two merchants is itself a hint to compare them.
    if entities[:banks].size >= 2 || entities[:merchants].size >= 2
      votes[:compare] += WEAK
      strength = :weak if strength == :none
    end
    [ votes, strength ]
  end

  def nothing_found?(votes, entities)
    votes.values.all?(&:zero?) && entities.values.all?(&:empty?)
  end

  # ---- Entities ----------------------------------------------------------------

  # Every catalogue phrase, longest first, matched exactly; then a second
  # pass that forgives one typo per word. A word belongs to one entity only.
  def find_entities
    found = DashboardContext::ENTITY_KINDS.index_with { [] }
    phrases = @catalog.entries.flat_map { |entry| entry.names.map { |name| [ entry, split(name) ] } }
                      .sort_by.with_index { |(_, words), index| [ -words.size, index ] }
    [ false, true ].each do |forgiving|
      phrases.each do |entry, phrase|
        positions_of(phrase, forgiving: forgiving).each do |start|
          range = start...(start + phrase.size)
          next if range.any? { |i| @used[i] }

          range.each { |i| @used[i] = true }
          found[entry.kind] |= [ entry.code ]
          @typos_fixed = true if forgiving
        end
      end
    end
    found[:transaction_refs] = @references
    found
  end

  # Something that looks like a bank or merchant name but is not in the
  # catalogue: "Atlantis Bank", "merchant Zeta". Reported, never guessed at.
  def unrecognised_names
    names = []
    @words.each_with_index do |word, i|
      if word == "bank" && i.positive? && !@used[i] && name_like?(i - 1)
        names << "#{@originals[i - 1]} #{@originals[i]}"
      elsif word == "merchant" && i + 1 < @words.size && name_like?(i + 1)
        names << @originals[i + 1]
      end
    end
    names.uniq
  end

  def name_like?(index)
    !@used[index] && NOT_A_NAME.exclude?(@words[index]) && !cue_word?(@words[index])
  end

  def cue_word?(word)
    CUES.values.flat_map { |cues| cues[:strong] + cues[:weak] }.any? { |cue| split(cue).size == 1 && same_word?(word, cue) == :exact }
  end

  # ---- Time and urgency -------------------------------------------------------

  def find_time
    TIME_PHRASES.find { |_, phrases| phrases.any? { |phrase| positions_of(split(phrase), forgiving: false).any? } }&.first
  end

  def urgent?
    URGENT_WORDS.any? { |word| mentions?(word) }
  end

  # ---- Confidence ---------------------------------------------------------------

  # How sure of the task, plus what was recognised, minus doubts.
  def confidence(cue_strength, entities, time_preset, close_call, unrecognised)
    score = BASE.fetch(cue_strength)
    score += ENTITY_BONUS if entities.values.any?(&:any?)
    score += TIME_BONUS if time_preset
    score -= CLOSE_CALL_PENALTY if close_call
    score -= TYPO_PENALTY if @typos_fixed
    score -= UNKNOWN_NAME_PENALTY if unrecognised.any?
    score.clamp(0.0, MAX_CONFIDENCE).round(2)
  end

  # ---- Word matching ------------------------------------------------------------

  def split(phrase) = phrase.downcase.scan(/[a-z0-9]+/)

  # True if the goal contains the cue (a word or a phrase), exactly or with
  # one forgiven typo. A forgiven typo is remembered for the confidence.
  def mentions?(cue)
    phrase = split(cue)
    return true if positions_of(phrase, forgiving: false).any?
    return false if positions_of(phrase, forgiving: true).empty?

    @typos_fixed = true
  end

  # Start positions where the phrase appears in the goal's words.
  def positions_of(phrase, forgiving:)
    (0..(@words.size - phrase.size)).select do |start|
      kinds = phrase.each_with_index.map { |word, offset| same_word?(@words[start + offset], word) }
      kinds.none?(&:nil?) && (forgiving ? kinds.include?(:typo) : kinds.all?(:exact))
    end
  end

  # :exact when the stems match, :typo when both words are at least five
  # letters and one edit apart, nil otherwise.
  def same_word?(typed, known)
    return :exact if stem(typed) == stem(known)
    return :typo if typed.length >= 5 && known.length >= 5 && (one_edit?(typed, known) || one_edit?(stem(typed), stem(known)))

    nil
  end

  # A deliberately small stemmer: drops -ing, -ed or -s, then a final -e,
  # as long as three letters remain. "failing", "failed", "fails" -> "fail".
  def stem(word)
    base = word.sub(/(ing|ed|s)\z/, "")
    base = word if base.length < 3
    trimmed = base.sub(/e\z/, "")
    trimmed.length >= 3 ? trimmed : base
  end

  # One letter added, dropped or changed, or two neighbours swapped.
  def one_edit?(a, b)
    return false if (a.length - b.length).abs > 1 || a == b

    prefix = 0
    prefix += 1 while prefix < a.length && prefix < b.length && a[prefix] == b[prefix]
    rest_a = a[prefix..]
    rest_b = b[prefix..]
    rest_a[1..] == rest_b[1..] ||                                   # one letter changed
      rest_a[1..] == rest_b || rest_a == rest_b[1..] ||             # one letter added or dropped
      (rest_a.length >= 2 && rest_a[0] == rest_b[1] && rest_a[1] == rest_b[0] && rest_a[2..] == rest_b[2..]) # swapped
  end
end
