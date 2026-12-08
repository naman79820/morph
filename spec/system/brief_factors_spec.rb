require "rails_helper"

# The brief's factors as a judge meets them: one click on "Why this layout"
# names the factors in play and what each one changed, and the change is
# on screen.
RSpec.describe "What shaped this layout", type: :system do
  include_context "with demo data"

  let(:flagship) { "investigate_failures" }

  def open_inspector
    find(".bar-toggle").click if page.has_css?(".bar-toggle", visible: :visible, wait: 0)
    click_button "Why this layout"
    expect(page).to have_css(".inspector-summary")
  end

  def summary = find(".inspector-summary").text

  it "gives a narrow desktop window every step in one scroll, and says the mouse is why" do
    resize_window(390, 844)
    visit app_path
    wait_for_goal("")
    choose_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-viewport='phone'][data-flow='scroll']")
    expect(page).to have_css(".step-heading", minimum: 4, visible: :all)
    open_inspector
    expect(summary).to include("Screen: Narrow · Device: Mouse")
    expect(find("[data-factor='device']")).to have_text("a narrow window used with a mouse is not a phone")
  end

  it "gives a phone the same space one step at a time, and says touch is why" do
    emulate_phone
    visit app_path
    wait_for_goal("")
    choose_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-viewport='phone'][data-flow='stepped']")
    expect(page).to have_css(".pager", text: /Step\s+1 of 4/)
    open_inspector
    expect(summary).to include("Screen: Narrow · Device: Touch")
    expect(find("[data-factor='device']")).to have_text("One step at a time, with Next and Previous")
  end

  it "names every factor of an urgent goal in one line, and the step order" do
    visit app_path
    choose_goal("investigate_kaveri")
    open_inspector
    # The inspector docks beside the layout on a wide window, so the layout
    # may have the medium width while it is open.
    expect(summary).to match(/\ATask: Investigate · Urgency: High · Screen: (Wide|Medium) · Device: Mouse · History: None yet · Profile: Default · Density: Compact\z/)
    expect(find("[data-factor='task']")).to have_text("Failed transactions → Root cause → Related events → Resolution")
    expect(find("[data-factor='urgency']")).to have_text("Raised")
  end

  it "states the density: comfortable on the overview, compact once a goal is stated" do
    visit app_path
    wait_for_goal("")
    expect(page).to have_css("#dashboard-grid[data-density='comfortable']")
    open_inspector
    expect(summary).to end_with("Density: Comfortable")
    visit app_path(goal: goal_text(flagship))
    expect(page).to have_css("#dashboard-grid[data-density='compact']")
    open_inspector
    expect(find("[data-factor='density']")).to have_text("Tighter than the overview (comfortable), so the whole task fits")
  end

  it "shows a pin moving a widget, on its card and in the history factor" do
    visit app_path
    choose_goal(flagship)
    click_button "Pin Issuer bank health"
    wait_for_goal(flagship)
    expect(page).to have_css("#widget-bank_health .widget-note", text: "Moved up")
    open_inspector
    expect(summary).to include("History: 1 pin")
    expect(find("[data-factor='history']")).to have_text("Your feedback moved Issuer bank health")
  end

  it "puts the answer first for the simplified profile, and says so" do
    visit app_path
    choose_profile("Simplified")
    choose_goal(flagship)
    expect(page.first(".step-heading", visible: :visible)).to have_text("Root cause")
    open_inspector
    expect(find("[data-factor='task']")).to have_text("Answer first: the cause comes before the symptom")
    expect(summary).to include("Profile: Simplified · Density: Spacious")
  end
end
