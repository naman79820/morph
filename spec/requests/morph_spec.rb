require "rails_helper"

RSpec.describe "POST /morph", type: :request do
  include_context "with demo data"

  def morph(body)
    post "/morph", params: body.to_json, headers: { "CONTENT_TYPE" => "application/json" }
    response.parsed_body
  end

  let(:intent) { SampleIntents::ALL.fetch("investigate_kaveri") }

  it "returns the layout plan for an intent and viewport" do
    plan = morph(intent: intent, viewport: "desktop")

    expect(response).to have_http_status(:ok)
    expect(plan["steps"].pluck("title")).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
    expect(plan.slice("viewport", "device", "columns", "density", "profile")).to eq(
      "viewport" => "desktop", "device" => "pointer", "columns" => 12, "density" => "compact", "profile" => "default"
    )
    expect(plan["intent"]["task_type"]).to eq("investigate")
  end

  it "gives each placement its grid position, score and reason" do
    plan = morph(intent: intent, viewport: "desktop")
    heatmap = plan["placements"].find { |p| p["widget_id"] == "bank_hour_heatmap" }
    expect(heatmap).to include("step" => "cause", "size" => "expanded", "col" => 1, "col_span" => 12, "score" => 1.7)
    expect(heatmap["reason"]).to include("Kaveri Bank and UPI, the bank and payment method in your goal")
    expect(plan["placements"].size + plan["parked"].size).to eq(20)
  end

  describe "with a typed goal" do
    it "runs the intent engine and says which tier answered" do
      plan = morph(goal: "Why are Kaveri Bank UPI payments failing?", viewport: "desktop")

      expect(response).to have_http_status(:ok)
      expect(plan["engine"]).to include("tier" => "rules", "label" => "Rules", "confidence" => 0.8, "cached" => false)
      expect(plan["intent"]).to include("task_type" => "investigate", "source" => "rules")
      expect(plan["intent"]["entities"]).to include("banks" => [ "kaveri" ], "payment_methods" => [ "upi" ])
      expect(plan["steps"].pluck("title")).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
    end

    it "marks a best guess as low confidence, with a message and no error" do
      plan = morph(goal: "what's going on with UPI", viewport: "desktop")
      expect(response).to have_http_status(:ok)
      expect(plan["engine"]).to include("tier" => "rules_low_confidence", "label" => "Rules, low confidence")
      expect(plan["engine"]["message"]).to start_with("I was not sure what you meant")
      expect(plan["placements"]).not_to be_empty
    end

    it "returns no plan, only a message, when nothing is understood" do
      body = morph(goal: "asdf qwerty", viewport: "desktop")
      expect(response).to have_http_status(:ok)
      expect(body.keys).to eq([ "engine" ])
      expect(body["engine"]).to include("tier" => "none")
      expect(body["engine"]["message"]).to include("I could not tell what you want to do")
    end

    it "leaves out a name it does not know and says so" do
      plan = morph(goal: "investigate Atlantis Bank failures", viewport: "desktop")
      expect(plan["intent"]["entities"]["banks"]).to be_empty
      expect(plan["engine"]["unrecognised"]).to eq([ "Atlantis Bank" ])
    end

    it "gives widgets a key for the data they should show, shared by goals with the same entities and time" do
      keys = [ "Investigate today's failed transactions", "why did payments fail today" ].map { |goal| morph(goal: goal, viewport: "desktop")["context_key"] }
      expect(keys.uniq.size).to eq(1)
      expect(morph(goal: "Why are Kaveri Bank UPI payments failing?", viewport: "desktop")["context_key"]).not_to eq(keys.first)
      expect(morph(intent: nil, viewport: "desktop")["context_key"]).to eq("dashboard")
    end

    it "marks an explicitly posted intent as edited by the user" do
      expect(morph(intent: intent, viewport: "desktop")["engine"]).to include("tier" => "edited", "label" => "Edited by you")
    end

    it "sets an anonymous visitor cookie" do
      morph(goal: "investigate failed payments", viewport: "desktop")
      expect(response.cookies["visitor_id"]).to be_present
    end
  end

  it "plans for the viewport it is given" do
    expect(morph(intent: intent, viewport: "phone")["columns"]).to eq(1)
    expect(morph(intent: intent, viewport: "tablet")["placements"].size).to eq(8)
  end

  it "returns the dashboard's calm overview for a null intent" do
    plan = morph(intent: nil, viewport: "desktop")
    expect(plan["intent"]).to be_nil
    expect(plan["placements"].pluck("widget_id")).to eq(%w[kpi_gmv kpi_success_rate kpi_failed retry_recovery
                                                         volume_timeline alerts bank_health method_failure_rates])
    expect(plan["parked"].size).to eq(12)
  end

  it "applies the dashboard's own pins and dismissals for a null intent" do
    plan = morph(intent: nil, viewport: "desktop", pinned: [ "top_merchants" ], dismissed: [ "alerts" ])
    expect(plan["placements"].pluck("widget_id")).to include("top_merchants")
    expect(plan["placements"].pluck("widget_id")).not_to include("alerts")
  end

  it "pins and dismisses widgets for the intent's task type" do
    plan = morph(intent: intent, viewport: "desktop", pinned: [ "settlement_summary" ], dismissed: [ "failed_transactions" ])
    expect(plan["placements"].pluck("widget_id")).to include("settlement_summary")
    dismissed = plan["parked"].find { |p| p["widget_id"] == "failed_transactions" }
    expect(dismissed["reason"]).to eq("You dismissed this for this kind of task")
  end

  it "answers 422 for pins that are not widget ids" do
    expect(morph(intent: intent, viewport: "desktop", pinned: [ "nonsense" ])["errors"]).to eq([ "pinned must be a list of widget ids" ])
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "answers 422 with clear errors for an invalid intent" do
    body = morph(intent: intent.merge(task_type: "dance", confidence: 3), viewport: "desktop")
    expect(response).to have_http_status(:unprocessable_content)
    expect(body["errors"]).to contain_exactly(
      "intent: task_type must be one of: investigate, report, resolve, compare, monitor",
      "intent: confidence must be a number from 0 to 1"
    )
  end

  it "answers 422 for a missing or unknown viewport, profile or entity code" do
    expect(morph(intent: intent)["errors"]).to eq([ "viewport must be one of: desktop, tablet, phone" ])
    expect(morph(intent: intent, viewport: "desktop", profile: "night")["errors"].first).to start_with("profile must be one of")
    unknown = intent.merge(entities: { banks: [ "atlantis" ] })
    expect(morph(intent: unknown, viewport: "desktop")["errors"]).to eq([ 'entities.banks: unknown code "atlantis"' ])
    expect(response).to have_http_status(:unprocessable_content)
  end

  it "answers 422 for a body that is not JSON" do
    post "/morph", params: "{not json", headers: { "CONTENT_TYPE" => "application/json" }
    expect(response).to have_http_status(:unprocessable_content)
    expect(response.parsed_body["errors"]).to eq([ "request body must be valid JSON" ])
  end
end
