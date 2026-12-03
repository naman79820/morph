require "rails_helper"

RSpec.describe "Inferred intent and profiles", type: :request do
  include_context "with demo data"

  def json(method, path, body = nil)
    public_send(method, path, params: body&.to_json, headers: { "CONTENT_TYPE" => "application/json" })
    response.parsed_body
  end

  describe "POST /alerts/simulate" do
    it "returns the seeded Kaveri alert, marked as simulated, with the intent inferred from it" do
      body = json(:post, "/alerts/simulate")
      expect(response).to have_http_status(:ok)
      expect(body["simulated"]).to be(true)
      expect(body["alert"]).to eq("title" => "Kaveri Bank UPI success rate below 85%", "severity" => "critical")
      expect(body["intent"]).to include("task_type" => "investigate", "source" => "inferred", "urgency" => "high", "confidence" => 0.9)
      expect(Alert.where(simulated: true)).to be_empty # nothing is stored
    end

    it "gives the investigation plan, labelled as inferred from an alert" do
      intent = json(:post, "/alerts/simulate")["intent"]
      plan = json(:post, "/morph", intent: intent, viewport: "desktop")

      expect(plan["engine"]).to include("tier" => "inferred_alert", "label" => "Inferred from an alert", "confidence" => 0.9)
      expect(plan["steps"].pluck("title")).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
      expected = LayoutPlanner.plan(intent: IntentSpec.from_h(intent), registry: Widgets.registry, viewport: :desktop)
      expect(plan["placements"].pluck("widget_id")).to eq(expected.placements.map(&:widget_id))
    end
  end

  describe "the behaviour suggestion" do
    def interest(action, widget)
      json(:post, "/feedback", feedback_action: action, task_type: "report", widget_id: widget, goal: "settlement report")
    end

    it "appears only once the rule is met" do
      interest("restore", "failed_transactions")
      expect(response).to have_http_status(:no_content)
      interest("pin", "failure_reasons")
      expect(response).to have_http_status(:no_content)

      body = interest("restore", "bank_hour_heatmap")
      expect(response).to have_http_status(:ok)
      expect(body).to eq("suggestion" => { "task_type" => "investigate" })
    end

    it "is not offered for old activity" do
      interest("restore", "failed_transactions")
      interest("pin", "failure_reasons")
      Interaction.update_all(created_at: 11.minutes.ago)
      interest("restore", "bank_hour_heatmap")
      expect(response).to have_http_status(:no_content)
    end
  end

  describe "PATCH /profile" do
    it "stores the visitor's profile and uses it for their plans" do
      default = json(:post, "/morph", goal: "Investigate today's failed transactions", viewport: "desktop")
      json(:patch, "/profile", profile: "low_vision")
      expect(response).to have_http_status(:no_content)
      expect(Visitor.sole.profile).to eq("low_vision")

      plan = json(:post, "/morph", goal: "Investigate today's failed transactions", viewport: "desktop")
      expect(plan.slice("profile", "flow", "density")).to eq("profile" => "low_vision", "flow" => "stepped", "density" => "spacious")
      expect(plan["placements"].size).to be < default["placements"].size
    end

    it "renders the page for the stored profile" do
      json(:patch, "/profile", profile: "simplified")
      get root_path(goal: "Investigate today's failed transactions")
      page = Nokogiri::HTML(response.body)
      expect(page.at_css("html")["data-profile"]).to eq("simplified")
      expect(page.at_css("#dashboard-grid")["data-flow"]).to eq("stepped")
      expect(page.css(".step-heading .step-title").map(&:text).first(3)).to eq([ "Root cause", "Failed transactions", "Resolution" ])
      expect(page.css("#dashboard-grid > .step-heading:not([data-off-step])").size).to eq(1)
    end

    it "rejects an unknown profile" do
      body = json(:patch, "/profile", profile: "night")
      expect(response).to have_http_status(:unprocessable_content)
      expect(body["errors"].first).to start_with("profile must be one of")
    end

    it "keeps the profile through a reset of what Morph has learned" do
      json(:patch, "/profile", profile: "keyboard_only")
      delete "/feedback"
      expect(Visitor.sole.profile).to eq("keyboard_only")
    end
  end
end
