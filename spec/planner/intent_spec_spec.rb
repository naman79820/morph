require "rails_helper"

RSpec.describe IntentSpec do
  let(:valid) do
    { "task_type" => "investigate", "entities" => { "banks" => [ "kaveri" ] }, "time_range" => { "preset" => "today" },
      "urgency" => "high", "confidence" => 0.9, "source" => "llm", "goal_text" => "Why is Kaveri failing?" }
  end

  def errors_for(overrides)
    described_class.from_h(valid.merge(overrides))
    []
  rescue IntentSpec::Invalid => e
    e.errors
  end

  it "builds a spec from JSON-style data, filling every entity kind" do
    spec = described_class.from_h(valid)
    expect(spec.task_type).to eq(:investigate)
    expect(spec.urgency).to eq(:high)
    expect(spec.source).to eq(:llm)
    expect(spec.entities).to eq(banks: [ "kaveri" ], merchants: [], payment_methods: [], failure_reasons: [], transaction_refs: [])
    expect(spec.named_entity_kinds).to eq([ :banks ])
  end

  it "defaults entities, time range and urgency" do
    spec = described_class.from_h(task_type: "monitor", confidence: 1, source: "rules")
    expect(spec.urgency).to eq(:normal)
    expect(spec.time_range).to eq(preset: :today, from: nil, to: nil)
    expect(spec.named_entity_kinds).to be_empty
  end

  it "rejects unknown task types, sources, urgency and fields" do
    expect(errors_for("task_type" => "dance")).to include(a_string_starting_with("task_type must be one of"))
    expect(errors_for("source" => "guess")).to include(a_string_starting_with("source must be one of"))
    expect(errors_for("urgency" => "panic")).to include(a_string_starting_with("urgency must be one of"))
    expect(errors_for("layout" => "grid")).to include("unknown fields: layout")
  end

  it "rejects a confidence outside 0..1" do
    expect(errors_for("confidence" => 1.4)).to include("confidence must be a number from 0 to 1")
    expect(errors_for("confidence" => "high")).to include("confidence must be a number from 0 to 1")
  end

  it "rejects malformed entities" do
    expect(errors_for("entities" => { "planets" => [ "mars" ] })).to include("unknown entity kinds: planets")
    expect(errors_for("entities" => { "banks" => "kaveri" })).to include("entities.banks must be a list of codes")
  end

  it "requires a valid time range" do
    expect(errors_for("time_range" => { "preset" => "someday" })).to include(a_string_starting_with("time_range.preset must be one of"))
    expect(errors_for("time_range" => { "preset" => "custom", "from" => "noon" }))
      .to include("time_range.from and time_range.to must be ISO 8601 times for a custom range")
    expect(errors_for("time_range" => { "preset" => "custom", "from" => "2026-12-03T12:00:00+05:30", "to" => "2026-12-03T11:00:00+05:30" }))
      .to include("time_range.from must be before time_range.to")
  end

  it "reports every problem at once" do
    expect(errors_for("task_type" => "dance", "confidence" => 7, "source" => nil).size).to eq(3)
  end

  it "rejects anything that is not an object" do
    expect { described_class.from_h("investigate") }.to raise_error(IntentSpec::Invalid, /JSON object/)
  end

  it "labels the hand-written samples as samples, not as classifier output" do
    expect(SampleIntents.names.map { |name| SampleIntents.fetch(name).source }.uniq).to eq([ :sample ])
  end

  it "validates every sample intent" do
    expect(SampleIntents.names.map { |name| SampleIntents.fetch(name).task_type })
      .to eq(%i[investigate investigate report resolve compare])
  end
end
