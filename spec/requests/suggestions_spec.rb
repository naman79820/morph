require "rails_helper"
require "webmock"

WebMock.disable! # only switched on inside the examples about the language model

# GET /understand: the rules tier's reading of a goal while it is typed.
RSpec.describe "Suggestions while typing", type: :request do
  include_context "with demo data"

  def understand(text)
    get "/understand", params: { q: text }
    response.parsed_body
  end

  it "says what the rules understand right now: task, time range and entities by name" do
    answer = understand("why are kaveri upi payments failing")
    expect(response).to have_http_status(:ok)
    expect(answer["understood"]).to include("task_type" => "investigate", "time_range" => "today", "confident" => true)
    expect(answer["understood"]["entities"]).to contain_exactly(
      { "kind" => "banks", "code" => "kaveri", "label" => "Kaveri Bank" },
      { "kind" => "payment_methods", "code" => "upi", "label" => "UPI" }
    )
  end

  it "follows the text as it grows" do
    expect(understand("kaveri")["understood"]["entities"].pluck("label")).to eq([ "Kaveri Bank" ])
    expect(understand("settlement report for yesterday")["understood"]).to include("task_type" => "report", "time_range" => "yesterday")
  end

  it "forgives a one-letter typo, as the rules tier does after submit" do
    expect(understand("why is kaveru failing")["understood"]["entities"].pluck("code")).to include("kaveri")
  end

  it "understands nothing from nonsense or an empty field, without an error" do
    expect(understand("zzzz qqqq")["understood"]).to be_nil
    expect(understand("")).to include("understood" => nil, "references" => [])
  end

  it "offers payment references that start with the word being typed" do
    reference = Transaction.order(occurred_at: :desc).pick(:reference)
    answer = understand("look at #{reference.first(12).downcase}")
    expect(answer["references"]).not_to be_empty
    expect(answer["references"]).to all(start_with(reference.first(12)))
    expect(answer["references"].size).to be <= SuggestionsController::REFERENCES_SHOWN
    expect(understand("look at payments")["references"]).to eq([])
  end

  it "echoes the text it answered for, so a late answer can be dropped" do
    expect(understand("  why   is kaveri down ")["query"]).to eq("why is kaveri down")
  end

  describe "the language model" do
    include WebMock::API

    around do |example|
      original = ENV.fetch("GROQ_API_KEY", nil)
      ENV["GROQ_API_KEY"] = "test-key-never-sent"
      WebMock.enable!
      WebMock.disable_net_connect!(allow_localhost: true)
      example.run
    ensure
      WebMock.reset!
      WebMock.disable!
      original ? ENV["GROQ_API_KEY"] = original : ENV.delete("GROQ_API_KEY")
    end

    def model_calls = WebMock::RequestRegistry.instance.times_executed(WebMock::RequestPattern.new(:post, LlmAdapters::Groq::ENDPOINT.to_s))

    it "is never called while typing, even for text the rules are unsure about and with a key set" do
      stub_request(:post, LlmAdapters::Groq::ENDPOINT.to_s)
      allow(IntentEngine).to receive(:new).and_call_original

      [ "something is off with money today", "zzzz qqqq", "why are kaveri upi payments failing" ].each { |text| understand(text) }

      expect(model_calls).to eq(0)
      expect(IntentEngine).not_to have_received(:new) # the engine that can reach the model is not even built
    end
  end
end
