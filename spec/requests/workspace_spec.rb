require "rails_helper"

# What the server renders for a goal, before any JavaScript runs.
RSpec.describe "Goal workspace rendered by the server", type: :request do
  include_context "with demo data"

  let(:page) { Nokogiri::HTML(response.body) }
  let(:flagship) { "Investigate today's failed transactions" }
  let(:kaveri) { "Why are Kaveri Bank UPI payments failing?" }
  let(:flagship_plan) do
    LayoutPlanner.plan(intent: IntentEngine.new(llm: nil).resolve(flagship).intent, registry: Widgets.registry, viewport: :desktop)
  end

  it "renders the goal's plan directly: explicit positions, step headings, stepper and widget library" do
    get root_path(goal: flagship)
    plan = flagship_plan

    grid = page.at_css("#dashboard-grid")
    expect(grid["data-mode"]).to eq("intent")
    expect(grid["style"]).to include("--columns: 12;", "grid-template-rows: auto var(--row-h)")
    heatmap = page.at_css("#widget-bank_hour_heatmap")
    planned = plan.placement("bank_hour_heatmap")
    expect(heatmap["style"]).to include("--col: #{planned.col}; --row: #{planned.row}; --cs: 12; --rs: 3;")
    expect(grid.css(".step-heading .step-title").map(&:text)).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
    expect(page.css(".stepper .step-title").map(&:text)).to eq(plan.steps.map(&:title))
    # The library lists parked widgets by area, in the plan's order within each.
    by_area = plan.parked.map(&:widget_id).group_by { |id| Widgets.registry.fetch(id).area }
    expected = Widgets::AREAS.keys.flat_map { |area| by_area.fetch(area, []) }
    expect(page.css(".dock-list .dock-chip").map { |chip| chip["data-widget-id"] }).to eq(expected)
  end

  it "keeps parked widgets in the page, hidden, with their transition name on the library entry" do
    get root_path(goal: flagship)
    parked = page.at_css("#widget-settlement_batches")
    expect(parked["hidden"]).not_to be_nil
    expect(parked["style"]).to include("view-transition-name: none")
    expect(page.at_css(".dock-chip[data-widget-id='settlement_batches']")["style"]).to include("view-transition-name: widget-settlement_batches")
    expect(page.css("article.widget").size).to eq(20)
  end

  it "puts widgets in plan order in the document, so tab order follows the layout" do
    get root_path(goal: flagship)
    plan = flagship_plan
    visible = page.css("article.widget:not([hidden])").map { |w| w["data-widget-id"] }
    expect(visible).to eq(plan.placements.map(&:widget_id))
  end

  it "plans for the viewport class in the cookie" do
    cookies[:morph_viewport] = "phone"
    get root_path(goal: flagship)
    expect(page.at_css("#dashboard-grid")["style"]).to include("--columns: 1;")
    expect(page.css("article.widget:not([hidden])").size).to eq(6)
  end

  it "loads widget data for the goal's entities" do
    get root_path(goal: kaveri)
    banks = page.css("#widget-failed_transactions tbody tr td:nth-child(4)").map(&:text).uniq
    expect(banks).to eq([ "Kaveri" ])
    key = DashboardContext.key_for(IntentEngine.new(llm: nil).resolve(kaveri).intent)
    expect(page.at_css("#widget-failed_transactions turbo-frame")["data-context"]).to eq(key)
  end

  it "shows the command bar and suggested goals on the dashboard, and marks the return control as the current page" do
    get root_path
    expect(page.at_css("form.command-bar input[name='goal']")).to be_present
    expect(page.css(".goal-chips a.chip").map(&:text)).to eq(SampleIntents::ALL.values.pluck(:goal_text))
    expect(page.at_css(".return-link")["aria-current"]).to eq("page")
    expect(page.at_css("#widget-library")["hidden"]).to be_nil # the overview's parked widgets are in it
    expect(page.css("#dashboard-grid .step-heading")).to be_empty
  end

  it "says which tier understood the goal" do
    get root_path(goal: kaveri)
    engine = JSON.parse(page.at_css("[data-controller~='morph']")["data-morph-engine-value"])
    expect(engine).to include("tier" => "rules", "label" => "Rules", "confidence" => 0.8)
  end

  it "stays on the dashboard with a helpful message when the goal is not understood" do
    get root_path(goal: "asdf qwerty")
    expect(response).to have_http_status(:ok)
    expect(page.at_css("#dashboard-grid")["data-mode"]).to eq("dashboard")
    expect(page.at_css(".engine-message").text).to include("I could not tell what you want to do")
    expect(page.at_css("#goal-input")["value"]).to eq("asdf qwerty")
  end

  describe "GET /widgets/:id" do
    def intent_json(goal) = IntentEngine.new(llm: nil).resolve(goal).intent.to_h.to_json

    it "returns the widget body as a Turbo Frame for the intent" do
      get widget_path("failed_transactions", intent: intent_json(kaveri))
      expect(response).to have_http_status(:ok)
      frame = page.at_css("turbo-frame#widget-body-failed_transactions")
      expect(frame.css("tbody tr td:nth-child(4)").map(&:text).uniq).to eq([ "Kaveri" ])
      expect(response.body).not_to include("<html")
    end

    it "uses the dashboard defaults without an intent" do
      get widget_path("failed_transactions")
      expect(page.at_css("turbo-frame")["data-context"]).to eq("dashboard")
      expect(page.css("tbody tr td:nth-child(4)").map(&:text).uniq.size).to be > 1
    end

    it "applies the intent's time range" do
      get widget_path("volume_timeline", intent: intent_json("Prepare yesterday's settlement report"))
      yesterday = Transaction.between((DemoDataSupport::DEMO_DAY - 1).in_time_zone, DemoDataSupport::DEMO_DAY.in_time_zone).count
      expect(page.at_css(".summary").text.squish).to include("#{ApplicationController.helpers.count(yesterday)} attempts yesterday")
    end

    it "answers 404 for an unknown widget and 422 for an intent that is not valid" do
      get widget_path("nonsense")
      expect(response).to have_http_status(:not_found)
      get widget_path("alerts", intent: "{not json")
      expect(response).to have_http_status(:unprocessable_content)
      get widget_path("alerts", intent: { task_type: "dance" }.to_json)
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
