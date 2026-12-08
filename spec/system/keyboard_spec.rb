require "rails_helper"

# The flagship flow from start to finish without touching the mouse.
RSpec.describe "Keyboard-only use", type: :system do
  include_context "with demo data"

  let(:goal) { "Investigate today's failed transactions" }

  it "completes the flagship flow with the keyboard alone" do
    visit root_path
    wait_for_goal("")

    # The skip link is the first stop and jumps past the header.
    press(:tab)
    expect(focused("textContent")).to eq("Skip to dashboard")
    press(:enter)

    # Type the goal in the command bar.
    press_with_control("k")
    expect(focused).to eq("goal-input")
    press(goal)
    expect(find("#goal-input").value).to eq(goal)
    press(:enter)
    wait_for_goal(goal)
    expect(focused).to eq("step-symptom")

    # Step through the goal's steps with the shortcuts.
    press_with_control(".")
    expect(focused).to eq("step-cause")
    press_with_control(".")
    expect(focused).to eq("step-context")
    press_with_control(",")
    expect(focused).to eq("step-cause")

    # The step navigation is reachable and works from the keyboard.
    tab_to(".step-button[data-step='action']")
    press(:enter)
    expect(focused).to eq("step-action")

    # Pin a widget.
    tab_to("#widget-resolution_actions .widget-pin")
    press(:enter)
    expect(page).to have_css("#widget-resolution_actions .widget-pin[aria-pressed='true']")
    wait_for_goal(goal)
    expect(focused("className")).to include("widget-pin")

    # Dismiss a widget; focus follows it to its entry in the widget library.
    tab_to("#widget-resolution_actions .widget-dismiss")
    press(:enter)
    expect(page).to have_css(".dock-chip[data-widget-id='resolution_actions']")
    wait_for_goal(goal)
    expect(focused("dataset.widgetId")).to eq("resolution_actions")

    # Restore it from the library; focus follows it back.
    press(:enter)
    expect(page).to have_css("#widget-resolution_actions", visible: :visible)
    wait_for_goal(goal)
    expect(focused).to eq("widget-resolution_actions")

    # Open the inspector, then close it with Escape.
    press_with_control("i")
    expect(page).to have_css("dialog.inspector[open]")
    press(:escape)
    expect(page).to have_no_css("dialog.inspector[open]")
    expect(page).to have_css("#dashboard-grid[data-viewport='desktop'][data-state='idle']")

    # Escape again leaves the goal for the dashboard.
    press(:escape)
    wait_for_goal("")
    expect(page).to have_css("article.widget", count: 8, visible: :visible)
  end

  it "reaches every control in a workspace with Tab, and never traps focus" do
    visit root_path
    choose_goal("investigate_failures")
    controls = [ ".return-link", "#goal-input", ".inspector-open", ".simulate-alert", "[data-token='task_type']", ".step-button",
                 ".widget-pin", ".widget-dismiss", ".dock summary", ".dock-chip", "label.profile-picker select" ]
    page.execute_script("document.activeElement.blur()")

    reached = []
    stuck = []
    300.times do
      press(:tab)
      # Did focus move to a different element than last time?
      moved = page.evaluate_script("(() => { const moved = document.activeElement !== window.lastFocused; window.lastFocused = document.activeElement; return moved })()")
      stuck << focused("outerHTML").to_s.first(100) unless moved
      controls.each { |selector| reached << selector if page.evaluate_script("document.activeElement.matches(#{selector.to_json})") }
      break if (controls - reached).empty?
    end
    expect(controls - reached.uniq).to be_empty
    expect(stuck).to be_empty # Tab always moved focus on: nothing trapped it
  end

  it "shows a visible focus ring on what it focuses" do
    visit root_path
    choose_goal("investigate_failures")
    [ ".return-link", ".step-button", ".widget-pin", ".dock-chip" ].each do |selector|
      tab_to(selector)
      outline = page.evaluate_script("(() => { const s = getComputedStyle(document.activeElement); return [s.outlineStyle, parseFloat(s.outlineWidth)] })()")
      expect(outline[0]).not_to eq("none"), selector
      expect(outline[1]).to be >= 2, selector
    end
  end
end
