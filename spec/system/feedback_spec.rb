require "rails_helper"

RSpec.describe "Feedback and adaptation in the browser", type: :system do
  include_context "with demo data"

  let(:flagship) { "investigate_failures" }

  before do
    visit root_path
    wait_for_goal("")
    choose_goal(flagship)
  end

  def reload_goal
    visit current_url
    wait_for_goal(flagship)
  end

  it "keeps a pin across a reload and shows the widget as pinned and moved" do
    original = measured_layout
    find(".dock-chip[data-widget-id='latency_percentiles']").click
    expect(page).to have_css("#widget-latency_percentiles", visible: :visible)
    wait_for_goal(flagship)
    reload_goal

    expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship, visitor: the_visitor)))
    expect(measured_layout).not_to eq(original)
    expect(page).to have_css("#widget-latency_percentiles .widget-pin[aria-pressed='true']")
    expect(page).to have_css("#widget-latency_percentiles .widget-note", text: "Brought in")
    expect(find("#widget-latency_percentiles .widget-note")["title"]).to eq("Brought in because you pinned it for investigations")
  end

  it "keeps a dismissal across a reload" do
    click_button "Dismiss Failed transactions"
    expect(page).to have_css(".dock-chip[data-widget-id='failed_transactions']")
    wait_for_goal(flagship)
    reload_goal

    expect(page).to have_no_css("#widget-failed_transactions", visible: :visible)
    expect(page).to have_css(".dock-chip[data-widget-id='failed_transactions']")
  end

  it "pins and unpins a placed widget with its pin button" do
    click_button "Pin Issuer bank health"
    expect(page).to have_css("#widget-bank_health .widget-pin[aria-pressed='true']")
    wait_for_goal(flagship)
    expect(page).to have_css("#widget-bank_health .widget-note", text: "Moved up")
    expect(the_visitor.feedback_for(:investigate)).to include(pinned: [ "bank_health" ], weights: { "bank_health" => 1.15 })

    click_button "Pin Issuer bank health"
    expect(page).to have_css("#widget-bank_health .widget-pin[aria-pressed='false']")
    wait_for_goal(flagship)
    expect(the_visitor.feedback_for(:investigate)).to include(pinned: [], weights: { "bank_health" => 1.15 })
  end

  it "resets what Morph has learned, after a confirmation, back to the original plan" do
    original = measured_layout
    click_button "Dismiss Failed transactions"
    expect(page).to have_css(".dock-chip[data-widget-id='failed_transactions']")
    wait_for_goal(flagship)
    expect(measured_layout).not_to eq(original)

    click_button "Why this layout"
    expect(page).to have_css("#dashboard-grid[data-viewport='tablet'][data-state='idle']") # the docked panel took the space
    dismiss_confirm { click_button "Reset what Morph has learned" }
    expect(WidgetFeedback.count).to eq(1) # declined: nothing forgotten

    accept_confirm("Reset what Morph has learned? This clears your pins, dismissals and learned weights.") do
      click_button "Reset what Morph has learned"
    end
    expect(page).to have_css("#widget-failed_transactions", visible: :visible)
    wait_for_goal(flagship)
    click_button "Close"
    expect(page).to have_css("#dashboard-grid[data-viewport='desktop'][data-state='idle']")

    expect(measured_layout).to eq(original)
    expect([ WidgetFeedback.count, Interaction.count ]).to eq([ 0, 0 ])
  end

  it "logs a token edit" do
    find("[data-token='banks']").select("Kaveri Bank")
    expect(page).to have_css(".tier-badge[data-tier='edited']")
    wait_for_goal(flagship)
    expect(Interaction.where(kind: "token_edit").sole.details).to eq("token" => "banks", "from" => "", "to" => "kaveri")
  end

  describe "dwell time" do
    def counted
      page.evaluate_script("Stimulus.getControllerForElementAndIdentifier(document.querySelector('.dashboard'), 'morph').dwellSeconds")
    end

    it "counts only widgets that are on screen" do
      sleep 3.2
      seconds = counted
      expect(seconds["failed_transactions"]).to be_between(2, 4)
      expect(seconds).not_to have_key("resolution_actions") # placed, but far below the fold
    end

    it "stops counting while the tab is hidden" do
      sleep 1.2
      page.execute_script("Object.defineProperty(document, 'visibilityState', { value: 'hidden', configurable: true })")
      frozen = counted["failed_transactions"]
      sleep 2.2
      expect(counted["failed_transactions"]).to eq(frozen)
    end

    it "stops counting when the user has gone quiet" do
      sleep 1.2
      page.execute_script("Stimulus.getControllerForElementAndIdentifier(document.querySelector('.dashboard'), 'morph').lastActivity = Date.now() - 31000")
      frozen = counted["failed_transactions"]
      sleep 2.2
      expect(counted["failed_transactions"]).to eq(frozen)
    end

    it "reports what it counted when the goal is left" do
      page.execute_script("Stimulus.getControllerForElementAndIdentifier(document.querySelector('.dashboard'), 'morph').dwellSeconds = { failed_transactions: 12, kpi_failed: 3 }")
      click_link "Dashboard"
      wait_for_goal("")
      expect(page).to have_css("#dashboard-grid[data-state='idle']")
      sleep 0.5
      expect(the_visitor.feedback_for(:investigate)[:weights]).to eq("failed_transactions" => 1.05)
    end
  end
end
