require "rails_helper"

RSpec.describe IntentEngine do
  include_context "with demo data"

  let(:store) { ActiveSupport::Cache::MemoryStore.new }

  # Stands in for the language model: counts calls and returns a canned answer.
  let(:model) do
    Class.new do
      attr_reader :calls
      attr_accessor :answer

      def initialize = @calls = 0
      def adapter = Struct.new(:name).new("Groq")

      def classify(text, _catalog)
        @calls += 1
        answer && LlmClassifier::Answer.new(intent: IntentSpec.from_h(answer.merge("goal_text" => text, "source" => "llm")), dropped: [])
      end
    end.new
  end

  let(:vague) { "what's going on with UPI" } # rules: monitor at 0.4, below the threshold
  let(:model_answer) do
    { "task_type" => "investigate", "entities" => { "payment_methods" => [ "upi" ] }, "confidence" => 0.8, "urgency" => "normal" }
  end

  def engine(llm: model, visitor: "v1") = described_class.new(llm: llm, visitor: visitor, store: store)

  it "uses the rules, without calling the model, when they are confident" do
    resolution = engine.resolve("Why are Kaveri Bank UPI payments failing?")
    expect(resolution.tier).to eq(:rules)
    expect(resolution.intent.to_h).to include(task_type: :investigate, source: :rules, confidence: 0.8)
    expect(resolution.labels[:banks]).to eq("kaveri" => "Kaveri Bank")
    expect(model.calls).to eq(0)
  end

  it "asks the model when the rules are below the threshold, and says the model answered" do
    model.answer = model_answer
    resolution = engine.resolve(vague)
    expect(resolution.tier).to eq(:llm)
    expect(resolution.tier_label("Groq")).to eq("Language model (Groq)")
    expect(resolution.intent.to_h).to include(task_type: :investigate, source: :llm)
  end

  it "falls back to the rules' best guess, marked low confidence, when the model fails" do
    model.answer = nil # a timeout, an error or invalid output all look like this
    resolution = engine.resolve(vague)
    expect(resolution.tier).to eq(:rules_low_confidence)
    expect(resolution.intent.task_type).to eq(:monitor)
    expect(resolution.message).to start_with("I was not sure what you meant")
  end

  it "falls back the same way when no key is set" do
    resolution = engine(llm: nil).resolve(vague)
    expect(resolution.tier).to eq(:rules_low_confidence)
    expect(resolution.tier_label(nil)).to eq("Rules, low confidence")
  end

  it "has no intent, and a helpful message instead of an error, when nothing is understood" do
    resolution = engine(llm: nil).resolve("asdf qwerty")
    expect(resolution.tier).to eq(:none)
    expect(resolution.intent).to be_nil
    expect(resolution.message).to include("I could not tell what you want to do", "investigate failed payments at Kaveri Bank")
  end

  it "lets the model rescue a goal the rules could not read at all" do
    model.answer = { "task_type" => "monitor", "confidence" => 0.7 }
    expect(engine.resolve("is everything ok right now").tier).to eq(:llm)
  end

  it "remembers model answers by normalised goal text" do
    model.answer = model_answer
    first = engine.resolve(vague)
    again = engine.resolve("  WHAT'S going on   with upi ")
    expect(model.calls).to eq(1)
    expect([ first.cached, again.cached ]).to eq([ false, true ])
    expect(again.intent.task_type).to eq(:investigate)
  end

  it "limits model calls per visitor and falls back to rules beyond the limit" do
    model.answer = model_answer
    tiers = Array.new(described_class::LLM_CALLS_PER_MINUTE + 2) { |i| engine.resolve("#{vague} #{i}").tier }
    expect(tiers.count(:llm)).to eq(described_class::LLM_CALLS_PER_MINUTE)
    expect(tiers.last(2)).to eq(%i[rules_low_confidence rules_low_confidence])
    expect(engine(visitor: "someone-else").resolve("#{vague} again").tier).to eq(:llm)
  end

  it "says which names it did not recognise" do
    resolution = engine(llm: nil).resolve("investigate Atlantis Bank failures")
    expect(resolution.unrecognised).to eq([ "Atlantis Bank" ])
    expect(resolution.message).to include("I do not know “Atlantis Bank”, so I left it out.")
  end

  it "drops a payment reference that does not exist instead of failing" do
    resolution = engine(llm: nil).resolve("why did PAY-20261203-999999 fail")
    expect(resolution.intent.entities[:transaction_refs]).to be_empty
    expect(resolution.message).to include("PAY-20261203-999999")
  end

  it "understands every suggested goal with no key set, by rules alone" do
    SampleIntents::ALL.each_value do |sample|
      resolution = engine(llm: nil).resolve(sample[:goal_text])
      expect(resolution.tier).to eq(:rules), sample[:goal_text]
      expect(resolution.intent.task_type.to_s).to eq(sample[:task_type])
      expect(resolution.intent.entities.reject { |_, codes| codes.empty? }.transform_values(&:sort)).to eq((sample[:entities] || {}).transform_values(&:sort))
    end
  end
end
