require "rails_helper"

RSpec.describe "Task timer runs", type: :request do
  include_context "with demo data"

  def json_headers = { "CONTENT_TYPE" => "application/json" }

  def record(session: self, **body)
    run = { mode: "dashboard", clicks: 12, duration_ms: 48_300, bank: "kaveri", method: "upi", viewport: "desktop" }.merge(body)
    session.post "/timer_runs", params: run.to_json, headers: json_headers
  end

  def results(session: self)
    session.get "/timer_runs"
    Nokogiri::HTML(session.response.body)
  end

  def average(page, mode, column) = page.at_css("tr[data-mode='#{mode}'] [data-average='#{column}']").text

  it "stores a run against the visitor and checks the answer on the server" do
    record
    expect(response).to have_http_status(:created)
    expect(response.parsed_body).to include("correct" => true, "seconds" => 48.3, "clicks" => 12)

    run = TimerRun.sole
    expect(run).to have_attributes(mode: "dashboard", clicks: 12, duration_ms: 48_300, correct: true, viewport: "desktop")
    expect(run.visitor).to eq(Visitor.sole)
  end

  it "marks a wrong answer, and never lets the browser say it was right" do
    record(bank: "northbridge", correct: true)
    expect(response.parsed_body["correct"]).to be(false)
    expect(TimerRun.sole.correct).to be(false)
  end

  it "shows no runs at all until one is recorded: nothing is seeded" do
    expect(TimerRun.count).to eq(0)
    page = results
    expect(page.text).to include("No runs recorded yet")
    expect(page.css("table")).to be_empty
  end

  it "shows each run and the averages per mode, from the recorded runs only" do
    record(mode: "dashboard", duration_ms: 60_000, clicks: 20)
    record(mode: "dashboard", duration_ms: 40_000, clicks: 10)
    record(mode: "workspace", duration_ms: 20_000, clicks: 4)
    record(mode: "workspace", duration_ms: 5_000, clicks: 1, bank: "lotus") # wrong: listed, not averaged

    page = results
    expect(%w[seconds clicks].map { |column| average(page, "dashboard", column) }).to eq(%w[50.0 15.0])
    expect(%w[seconds clicks].map { |column| average(page, "workspace", column) }).to eq(%w[20.0 4.0])
    expect(page.css(".timer-runs tbody tr").size).to eq(4)
    expect(page.at_css(".timer-compare").text.squish).to include("30.0 s faster (60%)", "11.0 fewer clicks")
  end

  it "waits for a correct run in each mode before comparing" do
    record(mode: "dashboard")
    expect(results.at_css(".timer-compare").text).to include("at least one correct run in each mode")
  end

  it "keeps one visitor's runs from another" do
    other = open_session
    record
    expect(results(session: other).text).to include("No runs recorded yet")
  end

  it "survives 'Reset what Morph has learned'" do
    post "/feedback", params: { feedback_action: "pin", task_type: "investigate", widget_id: "alerts", goal: "x" }.to_json, headers: json_headers
    record
    delete "/feedback"
    expect(WidgetFeedback.count).to eq(0)
    expect(TimerRun.count).to eq(1)
  end

  describe "validation" do
    {
      "an unknown mode" => { mode: "templates" },
      "clicks that are not a whole number" => { clicks: "many" },
      "a negative click count" => { clicks: -1 },
      "a duration of zero" => { duration_ms: 0 },
      "a duration over half an hour" => { duration_ms: TimerRun::MAX_DURATION_MS + 1 },
      "an unknown bank" => { bank: "nobank" },
      "an unknown payment method" => { method: "cheque" }
    }.each do |what, body|
      it "rejects #{what}" do
        record(**body)
        expect(response).to have_http_status(:unprocessable_content)
        expect(response.parsed_body["errors"]).not_to be_empty
        expect(TimerRun.count).to eq(0)
      end
    end

    it "rejects a body that is not JSON" do
      post "/timer_runs", params: "{nope", headers: json_headers
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it "keeps CSRF protection" do
    ActionController::Base.allow_forgery_protection = true
    record
    expect(response).to have_http_status(:unprocessable_content)
    expect(TimerRun.count).to eq(0)
  ensure
    ActionController::Base.allow_forgery_protection = false
  end

  it "rate limits each visitor" do
    TimerRunsController::WRITES_PER_MINUTE.times { record }
    record
    expect(response).to have_http_status(:too_many_requests)
  end
end
