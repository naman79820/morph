require "rails_helper"

RSpec.describe "Feedback", type: :request do
  include_context "with demo data"

  let(:goal) { "Investigate today's failed transactions" }

  def json_headers = { "CONTENT_TYPE" => "application/json" }

  def feedback(body, session: self)
    session.post "/feedback", params: body.to_json, headers: json_headers
  end

  def give(action, widget, session: self)
    feedback({ feedback_action: action, task_type: "investigate", widget_id: widget, goal: goal }, session: session)
  end

  def plan(session: self, goal_text: goal)
    session.post "/morph", params: { goal: goal_text, viewport: "desktop" }.to_json, headers: json_headers
    session.response.parsed_body
  end

  def placed(plan) = plan["placements"].pluck("widget_id")
  def layout(plan) = plan["placements"].map { |p| p.slice("widget_id", "size", "col", "row", "col_span", "row_span") }

  describe "changing the plan for the same goal" do
    it "gives a different plan after a pin, and says why the widget moved" do
      before = plan
      give("pin", "latency_percentiles")
      after = plan

      expect(response).to have_http_status(:ok)
      expect(placed(before)).not_to include("latency_percentiles")
      expect(layout(after)).not_to eq(layout(before))
      pinned = after["placements"].find { |p| p["widget_id"] == "latency_percentiles" }
      expect(pinned).to include("pinned" => true, "feedback_note" => "Brought in because you pinned it for investigations")
      expect(pinned["reason"]).to start_with("Brought in because you pinned it for investigations. Shows how slow payments were")
    end

    it "gives a different plan after a dismissal" do
      before = plan
      give("dismiss", "failed_transactions")
      after = plan

      expect(placed(before)).to include("failed_transactions")
      expect(placed(after)).not_to include("failed_transactions")
      expect(after["parked"].find { |p| p["widget_id"] == "failed_transactions" }["reason"]).to eq("You dismissed this for this kind of task")
    end

    it "gives a different plan after learned weights change, with no pin involved" do
      before = plan
      give("pin", "latency_percentiles")
      give("pin", "latency_percentiles")
      give("unpin", "latency_percentiles") # the pin is gone, the weight 1.3 stays
      after = plan

      moved = after["placements"].find { |p| p["widget_id"] == "latency_percentiles" }
      expect(moved).to include("pinned" => false, "score" => 1.04) # 0.8 fit x 1.3
      expect(moved["parts"]).to include("fit" => 0.8, "weight" => 1.3)
      expect(moved["feedback_note"]).to eq("Brought in because you have found it useful for investigations")
      expect(layout(after)).not_to eq(layout(before))
    end

    it "moves a widget up within the layout when it is pinned" do
      give("pin", "bank_health")
      note = plan["placements"].find { |p| p["widget_id"] == "bank_health" }["feedback_note"]
      expect(note).to eq("Moved up because you pinned it for investigations")
    end

    it "restores a dismissed widget, and remembers that it was once dismissed" do
      give("dismiss", "events_feed")
      give("dismiss", "events_feed")
      give("restore", "events_feed")
      row = Visitor.sole.widget_feedbacks.sole
      expect(row).to have_attributes(pinned: true, dismissed: false, weight: 0.85) # 1.0 - 0.15 - 0.15 + 0.15
      expect(placed(plan)).to include("events_feed")
    end

    it "keeps feedback to the task type it was given for" do
      give("dismiss", "settlement_summary")
      report = plan(goal_text: "Prepare yesterday's settlement report")
      expect(placed(report)).to include("settlement_summary")
    end
  end

  it "persists across requests and page loads for the same visitor" do
    give("pin", "latency_percentiles")
    get root_path(goal: goal)

    page = Nokogiri::HTML(response.body)
    widget = page.at_css("#widget-latency_percentiles")
    expect(widget["hidden"]).to be_nil
    expect(widget.at_css(".widget-pin")["aria-pressed"]).to eq("true")
    expect(widget.at_css(".widget-note").text).to eq("Brought in")
  end

  it "never lets one visitor's feedback affect another's" do
    other = open_session
    original = plan(session: other)

    give("pin", "latency_percentiles")
    give("dismiss", "failed_transactions")

    expect(layout(plan(session: other))).to eq(layout(original))
    expect(layout(plan)).not_to eq(layout(original))
    expect(Visitor.count).to eq(1) # the other visitor gave no feedback, so nothing is stored for them
  end

  describe "reset" do
    it "restores the original plan and clears pins, dismissals, weights and the log" do
      original = plan
      give("pin", "latency_percentiles")
      give("dismiss", "failed_transactions")
      feedback({ feedback_action: "token_edit", task_type: "investigate", goal: goal, token: "banks", from: "", to: "kaveri" })
      expect(Interaction.count).to eq(3)

      delete "/feedback"
      expect(response).to have_http_status(:no_content)
      expect(layout(plan)).to eq(layout(original))
      expect([ WidgetFeedback.count, Interaction.count ]).to eq([ 0, 0 ])
      expect(Visitor.count).to eq(1) # the visitor stays, so data kept elsewhere (timer runs) survives a reset
    end

    it "only forgets the visitor who asked" do
      other = open_session
      give("pin", "latency_percentiles", session: other)
      give("pin", "merchant_impact")

      delete "/feedback"
      expect(WidgetFeedback.pluck(:widget_id)).to eq([ "latency_percentiles" ])
    end
  end

  describe "dwell time" do
    def dwell(widgets, run: "run-00000001")
      post "/feedback/dwell", params: { task_type: "investigate", run: run, goal: goal, widgets: widgets }.to_json, headers: json_headers
    end

    it "raises the weight once per widget per run for a look of 10 seconds or more" do
      dwell({ "bank_health" => 25, "alerts" => 4 })
      dwell({ "bank_health" => 60 }) # the same run reported again
      expect(response).to have_http_status(:no_content)
      expect(WidgetFeedback.pluck(:widget_id, :weight, :dwell_bonus)).to eq([ [ "bank_health", 1.05, 0.05 ] ])
      expect(Interaction.where(kind: "dwell").sole.details).to include("seconds" => 25, "run" => "run-00000001")
    end

    it "stops adding once dwell has raised a weight by 0.2 in total" do
      8.times { |i| dwell({ "bank_health" => 60 }, run: "run-0000000#{i}") }
      expect(WidgetFeedback.sole).to have_attributes(weight: 1.2, dwell_bonus: 0.2)
      give("pin", "bank_health")
      expect(WidgetFeedback.sole.weight).to eq(1.35)
    end

    it "does not trust seconds beyond the cap or accept unknown widgets" do
      dwell({ "bank_health" => 86_400 })
      expect(Interaction.sole.details["seconds"]).to eq(60)
      dwell({ "nonsense" => 30 })
      expect(response).to have_http_status(:unprocessable_content)
    end
  end

  it "logs token edits without changing any weight" do
    feedback({ feedback_action: "token_edit", task_type: "investigate", goal: goal, token: "task_type", from: "investigate", to: "report" })
    expect(Interaction.sole).to have_attributes(kind: "token_edit", goal_text: goal,
                                                details: { "token" => "task_type", "from" => "investigate", "to" => "report" })
    expect(WidgetFeedback.count).to eq(0)
  end

  describe "protecting the write endpoints" do
    it "rejects invalid input with clear errors" do
      feedback({ feedback_action: "pin", task_type: "dance", widget_id: "alerts" })
      # "dashboard" is the scope of feedback given with no goal.
      expect(response.parsed_body["errors"]).to eq([ "task_type must be one of: investigate, report, resolve, compare, monitor, dashboard" ])
      feedback({ feedback_action: "pin", task_type: "investigate", widget_id: "nonsense" })
      expect(response.parsed_body["errors"]).to eq([ "widget_id must be a widget id" ])
      feedback({ feedback_action: "explode", task_type: "investigate", widget_id: "alerts" })
      expect(response).to have_http_status(:unprocessable_content)
      expect(WidgetFeedback.count).to eq(0)
    end

    it "requires a CSRF token" do
      ActionController::Base.allow_forgery_protection = true
      give("pin", "alerts")
      expect(response).to have_http_status(:unprocessable_content)
      expect(WidgetFeedback.count).to eq(0)

      get root_path
      token = Nokogiri::HTML(response.body).at_css("meta[name='csrf-token']")["content"]
      post "/feedback", params: { feedback_action: "pin", task_type: "investigate", widget_id: "alerts" }.to_json,
                        headers: json_headers.merge("X-CSRF-Token" => token)
      expect(response).to have_http_status(:no_content)
    ensure
      ActionController::Base.allow_forgery_protection = false
    end

    it "rate limits each visitor" do
      statuses = Array.new(FeedbackController::WRITES_PER_MINUTE + 1) { give("pin", "alerts") }
      expect(statuses.last).to eq(429)
      expect(statuses.first(FeedbackController::WRITES_PER_MINUTE).uniq).to eq([ 204 ])
      expect(response.parsed_body["errors"].first).to include("too many requests")
    end
  end

  it "stores no personal data: a visitor is only a random token and a chosen profile" do
    give("pin", "alerts")
    expect(Visitor.column_names).to match_array(%w[id token profile created_at updated_at])
    expect(Visitor.sole.token).to match(/\A[0-9a-f-]{36}\z/)
  end
end
