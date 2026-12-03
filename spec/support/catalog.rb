# The entity catalogue built straight from the demo generator's constants,
# so the pure classifier can be tested without a database.
module CatalogSupport
  Record = Struct.new(:name, :code, :short_name, :label, keyword_init: true)

  def self.catalog
    @catalog ||= EntityCatalog.build(
      banks: DemoData::Generator::BANKS.map { |b| Record.new(**b.slice(:name, :code, :short_name)) }.sort_by(&:name),
      merchants: DemoData::Generator::MERCHANTS.map { |m| Record.new(**m.slice(:name, :code)) }.sort_by(&:name),
      failure_reasons: DemoData::Generator::FAILURE_REASONS.map { |r| Record.new(**r.slice(:code, :label)) }.sort_by(&:code)
    )
  end

  # Runs every phrasing in the fixture through the rules tier.
  # Returns rows of { text:, correct:, confident:, got:, expected: }.
  def self.measure_rules
    YAML.load_file(Rails.root.join("spec/fixtures/goal_phrasings.yml")).map do |row|
      result = RulesClassifier.classify(row["text"], catalog: catalog)
      expected = [ row["task_type"], DashboardContext::ENTITY_KINDS.to_h { |kind| [ kind, Array(row[kind.to_s]).sort ] } ]
      got = result.intent && [ result.intent.task_type.to_s, result.intent.entities.transform_values(&:sort) ]
      { text: row["text"], correct: got == expected, confident: result.confidence >= IntentEngine::THRESHOLD,
        confidence: result.confidence, got: got, expected: expected }
    end
  end
end
