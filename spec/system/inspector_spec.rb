require "rails_helper"

RSpec.describe "The inspector: Why this layout", type: :system do
  include_context "with demo data"

  let(:goal) { "Urgent: why are Kaveri Bank UPI payments failing?" }

  before do
    visit root_path
    wait_for_goal("")
  end

  def open_with_goal
    type_goal(goal)
    wait_for_goal(goal)
    click_button "Why this layout"
    expect(page).to have_css("dialog.inspector[open]")
  end

  # The numbers shown for one widget, read back from the drawer.
  def shown(widget_id)
    row = find(".inspector-widget[data-widget-id='#{widget_id}']")
    %w[score fit entity_match urgency_boost weight].to_h { |part| [ part.to_sym, row.find("[data-part='#{part}']").text.to_f ] }
  end

  it "shows the goal, what was understood, the tier and its confidence" do
    open_with_goal
    within("dialog.inspector") do
      expect(page).to have_text(goal)
      expect(page).to have_text("Task: Investigate")
      expect(page).to have_text("Urgency: High")
      expect(page).to have_text("Bank: Kaveri Bank")
      expect(page).to have_text("Method: UPI")
      expect(page).to have_text("Understood by: Rules · 80% sure")
    end
  end

  it "shows every widget with the planner's own numbers" do
    open_with_goal
    plan = plan_for_goal(goal)

    (plan.placements + plan.parked).each do |entry|
      expected = { score: entry.score.round(2), fit: entry.parts[:fit], entity_match: entry.parts[:entity_match].round(2),
                   urgency_boost: entry.parts[:urgency_boost], weight: entry.parts[:weight] }
      expect(shown(entry.widget_id)).to eq(expected), entry.widget_id
    end
    expect(page).to have_css(".inspector-widget", count: 20)
  end

  it "lists each widget under its step with its reason, and parked widgets with why" do
    open_with_goal
    plan = plan_for_goal(goal)

    within("dialog.inspector") do
      plan.steps.each.with_index(1) { |step, number| expect(page).to have_css("h3", text: "STEP #{number}: #{step.title.upcase}") }
      expect(page).to have_css("h3", text: "IN THE DOCK (#{plan.parked.size})")
      heatmap = find(".inspector-widget[data-widget-id='bank_hour_heatmap']")
      expect(heatmap).to have_text(plan.placement("bank_hour_heatmap").reason)
      parked = find(".inspector-widget[data-widget-id='settlement_batches']")
      expect(parked).to have_text("Not needed for investigating")
    end
  end

  it "shows the learned weight after feedback, still equal to the planner's" do
    type_goal(goal)
    wait_for_goal(goal)
    click_button "Pin Issuer bank health"
    expect(page).to have_css("#widget-bank_health .widget-pin[aria-pressed='true']")
    wait_for_goal(goal)
    click_button "Why this layout"

    plan = plan_for_goal(goal, visitor: the_visitor)
    expect(shown("bank_health")).to include(weight: 1.15, score: plan.placement("bank_health").score.round(2))
    expect(find(".inspector-widget[data-widget-id='bank_health']")).to have_text("because you pinned it for investigations")
  end

  it "says what changed from the previous layout" do
    open_with_goal
    within("dialog.inspector") do
      expect(page).to have_text("Now in the dock:")
    end
    click_button "Close"

    click_button "Dismiss Failed transactions"
    expect(page).to have_css(".dock-chip[data-widget-id='failed_transactions']")
    wait_for_goal(goal)
    click_button "Why this layout"
    within(".inspector-changes") do
      expect(page).to have_text("Now in the dock: Failed transactions")
      expect(page).to have_text("Now shown:")
    end
  end

  it "opens and closes from the keyboard and keeps focus inside while open" do
    type_goal(goal)
    wait_for_goal(goal)
    find("body").send_keys([ :control, "i" ])
    expect(page).to have_css("dialog.inspector[open]")
    expect(page.evaluate_script("document.activeElement.closest('dialog') !== null")).to be(true)

    12.times { page.driver.browser.action.send_keys(:tab).perform }
    expect(page.evaluate_script("document.activeElement.closest('dialog') !== null")).to be(true)

    page.driver.browser.action.send_keys(:escape).perform
    expect(page).to have_no_css("dialog.inspector[open]")
    expect(page).to have_css("#dashboard-grid[data-mode='intent']") # Escape closed the drawer, not the workspace
  end

  it "explains itself on the full dashboard" do
    click_button "Why this layout"
    expect(page).to have_css("dialog.inspector[open]", text: "No goal: this is the full dashboard")
  end

  it "fits a 390px screen without sideways scrolling" do
    resize_window(390, 844)
    visit root_path
    wait_for_goal("")
    open_with_goal

    box = page.evaluate_script("(() => { const r = document.querySelector('dialog.inspector').getBoundingClientRect(); return [r.left, r.right, window.innerWidth, document.querySelector('.inspector-body').scrollWidth - document.querySelector('.inspector-body').clientWidth] })()")
    expect(box[0]).to be >= 0
    expect(box[1]).to be <= box[2]
    expect(box[3]).to be <= 0
    expect(page).to have_css(".inspector-widget", count: 20)
  end

  it "is readable in both themes" do
    open_with_goal
    contrast = <<~JS
      (() => {
        const lum = (c) => { const [r, g, b] = c.match(/[\\d.]+/g).slice(0, 3).map((v) => { v /= 255; return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4 }); return 0.2126 * r + 0.7152 * g + 0.0722 * b };
        const dialog = document.querySelector("dialog.inspector");
        const bg = lum(getComputedStyle(dialog).backgroundColor);
        return [".inspector-reason", ".inspector-parts", ".inspector-section h3"].map((selector) => {
          const fg = lum(getComputedStyle(dialog.querySelector(selector)).color);
          return (Math.max(fg, bg) + 0.05) / (Math.min(fg, bg) + 0.05);
        });
      })()
    JS
    %w[light dark].each do |theme|
      page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
      expect(page.evaluate_script(contrast)).to all(be >= 4.5), theme
    end
  end
end
