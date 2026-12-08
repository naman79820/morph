require "rails_helper"

RSpec.describe "The inspector: Why this layout", type: :system do
  include_context "with demo data"

  let(:goal) { "Urgent: why are Kaveri Bank UPI payments failing?" }

  before do
    visit app_path
    wait_for_goal("")
  end

  # On a desktop window the inspector docks beside the layout, which is then
  # re-planned for the space left: the tablet plan.
  def open_with_goal
    type_goal(goal)
    wait_for_goal(goal)
    click_button "Why this layout"
    expect(page).to have_css("dialog.inspector[open]")
    expect(page).to have_css("#dashboard-grid[data-viewport='tablet'][data-state='idle']")
  end

  # The numbers shown for one widget, read back from the panel.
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
    plan = plan_for_goal(goal, viewport: :tablet)

    (plan.placements + plan.parked).each do |entry|
      expected = { score: entry.score.round(2), fit: entry.parts[:fit], entity_match: entry.parts[:entity_match].round(2),
                   urgency_boost: entry.parts[:urgency_boost], weight: entry.parts[:weight] }
      expect(shown(entry.widget_id)).to eq(expected), entry.widget_id
    end
    expect(page).to have_css(".inspector-widget", count: 20)
  end

  it "lists each widget under its step with its reason, and parked widgets with why" do
    open_with_goal
    plan = plan_for_goal(goal, viewport: :tablet)

    within("dialog.inspector") do
      plan.steps.each.with_index(1) { |step, number| expect(page).to have_css("h3", text: "STEP #{number}: #{step.title.upcase}") }
      expect(page).to have_css("h3", text: "IN THE WIDGET LIBRARY (#{plan.parked.size})")
      heatmap = find(".inspector-widget[data-widget-id='bank_hour_heatmap']")
      expect(heatmap).to have_text(plan.placement("bank_hour_heatmap").reason)
      parked = find(".inspector-widget[data-widget-id='settlement_batches']")
      expect(parked).to have_text("Not needed for investigating")
    end
  end

  describe "docked beside the layout on a desktop window" do
    it "is a side panel, not a modal: the layout beside it is re-planned for the space left" do
      open_with_goal
      expect(page.evaluate_script("document.querySelector('dialog.inspector').matches(':modal')")).to be(false)
      expect(measured_layout).to eq(planned_layout(plan_for_goal(goal, viewport: :tablet)))

      panel_left = page.evaluate_script("document.querySelector('dialog.inspector').getBoundingClientRect().left")
      grid_right = page.evaluate_script("document.getElementById('dashboard-grid').getBoundingClientRect().right")
      expect(grid_right).to be <= panel_left
    end

    it "updates live while widgets are pinned and dismissed" do
      open_with_goal
      expect(shown("bank_health")[:weight]).to eq(1.0)

      click_button "Pin Issuer bank health"
      expect(page).to have_css("#widget-bank_health .widget-pin[aria-pressed='true']")
      expect(page).to have_css("dialog.inspector[open] .inspector-widget[data-widget-id='bank_health'] [data-part='weight']", text: "1.15")
      plan = plan_for_goal(goal, viewport: :tablet, visitor: the_visitor)
      expect(shown("bank_health")).to include(weight: 1.15, score: plan.placement("bank_health").score.round(2))
      expect(find(".inspector-widget[data-widget-id='bank_health']")).to have_text("you pinned it for")

      click_button "Dismiss Failed transactions"
      within(".inspector-changes") { expect(page).to have_text("Now in the widget library: Failed transactions") }
      expect(find(".inspector-widget[data-widget-id='failed_transactions']")).to have_text("You dismissed this for this kind of task")
    end

    it "gives the space back when closed" do
      open_with_goal
      click_button "Close"
      expect(page).to have_no_css("dialog.inspector[open]")
      expect(page).to have_css("#dashboard-grid[data-viewport='desktop'][data-state='idle']")
      expect(measured_layout).to eq(planned_layout(plan_for_goal(goal)))
    end

    it "opens with Ctrl+I, and Escape closes it without leaving the goal" do
      type_goal(goal)
      wait_for_goal(goal)
      press_with_control("i")
      expect(page).to have_css("dialog.inspector[open]")
      expect(page.evaluate_script("document.activeElement.closest('dialog') !== null")).to be(true)

      press(:escape)
      expect(page).to have_no_css("dialog.inspector[open]")
      expect(page).to have_css("#dashboard-grid[data-mode='intent']")
    end
  end

  it "explains itself on the dashboard, including why most widgets are in the library" do
    click_button "Why this layout"
    expect(page).to have_css("dialog.inspector[open]",
                             text: "No goal: this is the overview, the 8 widgets most useful for keeping watch. The other 12 are in the widget library.")
    within("dialog.inspector") do
      expect(find(".inspector-widget[data-widget-id='settlement_batches']")).to have_text("Hidden to keep the overview calm")
    end
  end

  describe "on a 390px phone" do
    before do
      resize_window(390, 844)
      visit app_path
      wait_for_goal("")
      type_goal(goal)
      wait_for_goal(goal)
      find(".bar-toggle").click # open the compact bar to reach the button
      click_button "Why this layout"
      # The drawer slides in from the right edge: it is measured at rest.
      find("dialog.inspector[open]")
      Timeout.timeout(5) { sleep 0.05 while page.evaluate_script("document.querySelector('dialog.inspector').getAnimations().some((a) => a.playState === 'running')") }
    end

    it "is a full-screen modal drawer that fits without sideways scrolling" do
      expect(page.evaluate_script("document.querySelector('dialog.inspector').matches(':modal')")).to be(true)
      box = page.evaluate_script("(() => { const r = document.querySelector('dialog.inspector').getBoundingClientRect(); const b = document.querySelector('.inspector-body'); return [r.left, r.right, window.innerWidth, b.scrollWidth - b.clientWidth] })()")
      expect(box[0]).to be >= 0
      expect(box[1]).to be <= box[2]
      expect(box[3]).to be <= 0
      expect(page).to have_css(".inspector-widget", count: 20)
    end

    it "keeps focus inside while open and returns to the page on Escape" do
      12.times { press(:tab) }
      expect(page.evaluate_script("document.activeElement.closest('dialog') !== null")).to be(true)
      press(:escape)
      expect(page).to have_no_css("dialog.inspector[open]")
      expect(page).to have_css("#dashboard-grid[data-mode='intent']")
    end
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
