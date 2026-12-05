# GET /understand?q=<text so far>
#
# What the rules tier makes of the text in the command bar while it is being
# typed, for the suggestion list: the task, time range and entities it would
# understand right now, and payment references that match the last word.
#
# Rules and the entity catalogue only. This controller never touches the
# intent engine, so the language model cannot be called while someone is
# typing; it may still be used after the goal is submitted (POST /morph).
# Read-only, so no CSRF token is needed.
class SuggestionsController < ApplicationController
  MAX_LENGTH = IntentSpec::MAX_GOAL_LENGTH
  REFERENCES_SHOWN = 5
  # The start of a payment reference, such as "PAY-2026" (case does not matter).
  REFERENCE_START = /\Apay-?[\d-]*\z/i

  def show
    text = params[:q].to_s.squish.first(MAX_LENGTH)
    render json: { query: text, understood: understood(text), references: references(text) }
  end

  private

  # { task_type:, time_range:, urgency:, entities: [{ kind:, code:, label: }],
  #   confident: } or nil when the rules recognise nothing yet.
  def understood(text)
    return nil if text.blank?

    catalog = EntityCatalog.from_database
    result = RulesClassifier.classify(text, catalog: catalog)
    intent = result.intent
    return nil unless intent

    entities = intent.entities.flat_map do |kind, codes|
      codes.map { |code| { kind: kind, code: code, label: catalog.label(kind, code) || code } }
    end
    { task_type: intent.task_type, time_range: intent.time_range[:preset], urgency: intent.urgency,
      entities: entities, confident: result.confidence >= IntentEngine::THRESHOLD }
  end

  # Payment references that start with the word being typed.
  def references(text)
    word = text.split.last.to_s
    return [] unless word.length >= 4 && word.match?(REFERENCE_START)

    Transaction.where("reference ILIKE ?", "#{Transaction.sanitize_sql_like(word)}%")
               .order(occurred_at: :desc).limit(REFERENCES_SHOWN).pluck(:reference)
  end
end
