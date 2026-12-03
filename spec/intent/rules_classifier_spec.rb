require "rails_helper"

# Pure: the catalogue is built from constants, so no example touches the database.
RSpec.describe RulesClassifier do
  def classify(text) = described_class.classify(text, catalog: CatalogSupport.catalog)
  def intent(text) = classify(text).intent

  describe "task type" do
    it "follows the strongest cue" do
      expect(intent("investigate failed payments").task_type).to eq(:investigate)
      expect(intent("settlement report for yesterday").task_type).to eq(:report)
      expect(intent("sort out refunds").task_type).to eq(:resolve)
      expect(intent("Kaveri vs Northbridge").task_type).to eq(:compare)
      expect(intent("keep an eye on UPI").task_type).to eq(:monitor)
    end

    it "treats two banks named together as a hint to compare" do
      expect(intent("Sahyadri and Lotus").task_type).to eq(:compare)
    end

    it "matches different forms of a word" do
      expect(%w[failing failed fails failures].map { |word| intent("payments #{word}").task_type }.uniq).to eq([ :investigate ])
    end
  end

  describe "entities" do
    it "finds banks, merchants, payment methods and failure reasons by name or alias" do
      found = intent("why are net banking payments at Deccan Trust Bank timing out for Urban Threads, timeouts everywhere").entities
      expect(found).to include(banks: [ "deccan" ], merchants: [ "urban-threads" ], payment_methods: [ "netbanking" ],
                               failure_reasons: [ "UPI_BANK_TIMEOUT" ])
    end

    it "prefers the longest name, so a word belongs to one entity" do
      expect(intent("investigate card declined at Kaveri Bank").entities).to include(
        failure_reasons: [ "CARD_DECLINED_ISSUER" ], payment_methods: [], banks: [ "kaveri" ]
      )
    end

    it "picks out payment references" do
      expect(intent("why did pay-20261203-007718 fail").entities[:transaction_refs]).to eq([ "PAY-20261203-007718" ])
    end

    it "never invents a name: an unknown bank is reported, not guessed" do
      result = classify("investigate Atlantis Bank failures")
      expect(result.intent.entities[:banks]).to be_empty
      expect(result.unrecognised).to eq([ "Atlantis Bank" ])
    end

    it "does not mistake ordinary words before 'bank' for a name" do
      expect(classify("which bank is failing").unrecognised).to be_empty
    end
  end

  describe "time range and urgency" do
    it "reads the supported time phrases and defaults to today" do
      presets = [ "refunds yesterday", "errors in the last hour", "report for this week", "failed payments" ]
                .map { |text| intent(text).time_range[:preset] }
      expect(presets).to eq(%i[yesterday last_hour last_7d today])
    end

    it "is urgent only when the goal says so, and 'now' is not such a word" do
      expect(intent("urgent: outage at Kaveri").urgency).to eq(:high)
      expect(intent("investigate failures now").urgency).to eq(:normal)
    end
  end

  describe "confidence" do
    it "adds up: strong cue 0.6, an entity +0.2, a time phrase +0.1" do
      expect(classify("investigate payments").confidence).to eq(0.6)
      expect(classify("investigate payments at Kaveri").confidence).to eq(0.8)
      expect(classify("investigate payments at Kaveri yesterday").confidence).to eq(0.9)
    end

    it "starts lower for weak cues and lowest for a name alone" do
      expect(classify("payments failed").confidence).to eq(0.4)
      expect(classify("Kaveri Bank").confidence).to eq(0.4) # 0.2 + 0.2, and the task defaults to monitor
      expect(intent("Kaveri Bank").task_type).to eq(:monitor)
    end

    it "loses 0.2 when two task types are within a point of each other" do
      result = classify("retry the failed payments") # resolve 1, investigate 1
      expect(result.confidence).to eq(0.2)
    end

    it "loses 0.1 for a corrected typo and 0.1 for an unknown name" do
      expect(classify("investgate payments").confidence).to eq(0.5)
      expect(classify("investigate Atlantis Bank").confidence).to eq(0.5)
    end

    it "forgives one typo only in words of five letters or more" do
      expect(intent("refnd the customer").task_type).to eq(:resolve)
      expect(classify("fxi it").intent).to be_nil
    end

    it "never claims certainty" do
      expect(classify("urgent: investigate why Kaveri Bank UPI failed yesterday, root cause").confidence).to be <= 0.95
    end

    it "returns no intent when nothing at all is recognised" do
      result = classify("hello there")
      expect(result.intent).to be_nil
      expect(result.confidence).to eq(0.0)
    end
  end

  it "is deterministic and marks its answers as coming from rules" do
    answers = Array.new(3) { intent("why is Kaveri UPI failing") }
    expect(answers.uniq.size).to eq(1)
    expect(answers.first.source).to eq(:rules)
  end
end
