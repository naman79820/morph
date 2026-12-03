require "rails_helper"
require "webmock"
WebMock.disable! # only switched on inside this file's examples

# The language-model tier with HTTP stubbed: no real call is ever made.
RSpec.describe LlmClassifier do
  include WebMock::API

  let(:catalog) { CatalogSupport.catalog }
  let(:adapter) { LlmAdapters::Groq.new(api_key: "test-key") }
  let(:classifier) { described_class.new(adapter) }
  let(:endpoint) { "https://api.groq.com/openai/v1/chat/completions" }
  let(:goal) { "money is not reaching Kaveri customers, urgent" }

  before do
    WebMock.enable!
    WebMock.disable_net_connect!(allow_localhost: true)
  end

  after do
    WebMock.reset!
    WebMock.disable!
  end

  def answer_with(content)
    stub_request(:post, endpoint).to_return(
      status: 200, headers: { "Content-Type" => "application/json" },
      body: { choices: [ { message: { role: "assistant", content: content } } ] }.to_json
    )
  end

  def model_json(**overrides)
    { task_type: "investigate", time_range: "today", urgency: "high", confidence: 0.82,
      entities: { banks: [ "kaveri" ], merchants: [], payment_methods: [], failure_reasons: [], transaction_refs: [] } }
      .merge(overrides).to_json
  end

  it "turns a valid answer into an IntentSpec marked as coming from the model" do
    answer_with(model_json)
    intent = classifier.classify(goal, catalog).intent

    expect(intent.to_h).to include(task_type: :investigate, urgency: :high, confidence: 0.82, source: :llm, goal_text: goal)
    expect(intent.entities[:banks]).to eq([ "kaveri" ])
  end

  it "sends the key as a bearer token and asks for strict JSON matching the schema" do
    answer_with(model_json)
    classifier.classify(goal, catalog)

    sent = nil
    assert_requested(:post, endpoint, times: 1) { |request| sent = request }
    body = JSON.parse(sent.body)
    expect(sent.headers["Authorization"]).to eq("Bearer test-key")
    expect(body["model"]).to eq("openai/gpt-oss-20b")
    expect(body.dig("response_format", "json_schema", "strict")).to be(true)
    expect(body["messages"].last["content"]).to include(goal)
  end

  it "gives up on a timeout" do
    stub_request(:post, endpoint).to_timeout
    expect(classifier.classify(goal, catalog)).to be_nil
  end

  it "gives up on an answer that is not valid JSON" do
    answer_with("Sure! The task is investigate.")
    expect(classifier.classify(goal, catalog)).to be_nil
  end

  it "gives up on JSON that is not a valid intent" do
    answer_with(model_json(task_type: "celebrate"))
    expect(classifier.classify(goal, catalog)).to be_nil
  end

  it "gives up when the provider answers with an error" do
    stub_request(:post, endpoint).to_return(status: 429, body: { error: { message: "rate limit" } }.to_json)
    expect(classifier.classify(goal, catalog)).to be_nil
  end

  it "drops an entity the model invented and keeps the real ones" do
    answer_with(model_json(entities: { banks: %w[kaveri atlantis], merchants: [ "zeta-mart" ], payment_methods: [ "upi" ],
                                       failure_reasons: [ "MADE_UP" ], transaction_refs: [ "PAY-20261203-999999" ] }))
    answer = classifier.classify(goal, catalog)

    expect(answer.intent.entities).to eq(banks: [ "kaveri" ], merchants: [], payment_methods: [ "upi" ],
                                         failure_reasons: [], transaction_refs: [])
    expect(answer.dropped).to contain_exactly("atlantis", "zeta-mart", "MADE_UP", "PAY-20261203-999999")
  end

  it "keeps a payment reference only if it was typed in the goal" do
    typed = "what happened to PAY-20261203-007718"
    answer_with(model_json(entities: { banks: [], merchants: [], payment_methods: [], failure_reasons: [],
                                       transaction_refs: [ "PAY-20261203-007718" ] }))
    expect(classifier.classify(typed, catalog).intent.entities[:transaction_refs]).to eq([ "PAY-20261203-007718" ])
  end

  it "has no adapter, and so no model tier, when no key is set" do
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GROQ_API_KEY").and_return(nil)
    expect(LlmAdapters.default).to be_nil
    expect(described_class.default).to be_nil

    allow(ENV).to receive(:[]).with("GROQ_API_KEY").and_return("from-the-environment")
    expect(LlmAdapters.default).to be_a(LlmAdapters::Groq)
  end
end
