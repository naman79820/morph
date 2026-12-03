require "rails_helper"

# What the server renders for a goal, before any JavaScript runs.
RSpec.describe "Goal workspace rendered by the server", type: :request do
  include_context "with demo data"

  let(:page) { Nokogiri::HTML(response.body) }

  it "renders the goal's plan directly: explicit positions, step headings, stepper and dock" do
    get root_path(goal: "investigate_failures")
    plan = LayoutPlanner.plan(intent: SampleIntents.fetch("investigate_failures"), registry: Widgets.registry, viewport: :desktop)

    grid = page.at_css("#dashboard-grid")
    expect(grid["data-mode"]).to eq("intent")
    expect(grid["style"]).to include("--columns: 12;", "grid-template-rows: auto var(--row-h)")
    heatmap = page.at_css("#widget-bank_hour_heatmap")
    planned = plan.placement("bank_hour_heatmap")
    expect(heatmap["style"]).to include("--col: #{planned.col}; --row: #{planned.row}; --cs: 12; --rs: 3;")
    expect(grid.css(".step-heading .step-title").map(&:text)).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
    expect(page.css(".stepper .step-title").map(&:text)).to eq(plan.steps.map(&:title))
    expect(page.css(".dock-list .dock-chip").map { |chip| chip["data-widget-id"] }).to eq(plan.parked.map(&:widget_id))
  end

  it "keeps parked widgets in the page, hidden, with their transition name on the dock chip" do
    get root_path(goal: "investigate_failures")
    parked = page.at_css("#widget-settlement_batches")
    expect(parked["hidden"]).not_to be_nil
    expect(parked["style"]).to include("view-transition-name: none")
    expect(page.at_css(".dock-chip[data-widget-id='settlement_batches']")["style"]).to include("view-transition-name: widget-settlement_batches")
    expect(page.css("article.widget").size).to eq(20)
  end

  it "puts widgets in plan order in the document, so tab order follows the layout" do
    get root_path(goal: "investigate_failures")
    plan = LayoutPlanner.plan(intent: SampleIntents.fetch("investigate_failures"), registry: Widgets.registry, viewport: :desktop)
    visible = page.css("article.widget:not([hidden])").map { |w| w["data-widget-id"] }
    expect(visible).to eq(plan.placements.map(&:widget_id))
  end

  it "plans for the viewport class in the cookie" do
    cookies[:morph_viewport] = "phone"
    get root_path(goal: "investigate_failures")
    expect(page.at_css("#dashboard-grid")["style"]).to include("--columns: 1;")
    expect(page.css("article.widget:not([hidden])").size).to eq(6)
  end

  it "loads widget data for the goal's entities" do
    get root_path(goal: "investigate_kaveri")
    banks = page.css("#widget-failed_transactions tbody tr td:nth-child(4)").map(&:text).uniq
    expect(banks).to eq([ "Kaveri" ])
    expect(page.at_css("#widget-failed_transactions turbo-frame")["data-context"]).to eq("investigate_kaveri")
  end

  it "shows goal chips on the dashboard and marks the return control as the current page" do
    get root_path
    expect(page.css(".goal-chips a.chip").map(&:text)).to eq(SampleIntents::ALL.values.pluck(:goal_text))
    expect(page.at_css(".return-link")["aria-current"]).to eq("page")
    expect(page.at_css(".dock")["hidden"]).not_to be_nil
    expect(page.css("#dashboard-grid .step-heading")).to be_empty
  end

  it "redirects an unknown goal to the dashboard" do
    get root_path(goal: "world_peace")
    expect(response).to redirect_to(root_path)
  end

  describe "GET /widgets/:id" do
    it "returns the widget body as a Turbo Frame for the goal" do
      get widget_path("failed_transactions", goal: "investigate_kaveri")
      expect(response).to have_http_status(:ok)
      frame = page.at_css("turbo-frame#widget-body-failed_transactions")
      expect(frame["data-context"]).to eq("investigate_kaveri")
      expect(frame.css("tbody tr td:nth-child(4)").map(&:text).uniq).to eq([ "Kaveri" ])
      expect(response.body).not_to include("<html")
    end

    it "uses the dashboard defaults without a goal" do
      get widget_path("failed_transactions")
      expect(page.at_css("turbo-frame")["data-context"]).to eq("dashboard")
      expect(page.css("tbody tr td:nth-child(4)").map(&:text).uniq.size).to be > 1
    end

    it "applies the goal's time range" do
      get widget_path("volume_timeline", goal: "settlement_report")
      yesterday = Transaction.between((DemoDataSupport::DEMO_DAY - 1).in_time_zone, DemoDataSupport::DEMO_DAY.in_time_zone).count
      expect(page.at_css(".summary").text).to include("#{ApplicationController.helpers.count(yesterday)} attempts yesterday")
    end

    it "answers 404 for an unknown widget and 422 for an unknown goal" do
      get widget_path("nonsense")
      expect(response).to have_http_status(:not_found)
      get widget_path("alerts", goal: "world_peace")
      expect(response).to have_http_status(:unprocessable_content)
    end
  end
end
