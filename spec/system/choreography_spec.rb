require "rails_helper"

# The morph's motion. These examples check what the choreography must never
# break: where things end up, what a screen reader hears, that the page
# stays clickable, and that an interrupted morph leaves nothing half-done.
RSpec.describe "The morph choreography", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }
  let(:report) { "Prepare yesterday's settlement report" }

  before do
    visit root_path
    wait_for_goal("")
  end

  after { slow_motion(1) }

  # Slows every animation on the page, so a spec can act in the middle of one.
  def slow_motion(rate)
    page.driver.browser.execute_cdp("Animation.enable")
    page.driver.browser.execute_cdp("Animation.setPlaybackRate", playbackRate: rate)
  end

  def submit_goal(text)
    page.execute_script(<<~JS, text)
      const input = document.getElementById("goal-input")
      input.value = arguments[0]
      input.form.requestSubmit()
    JS
  end

  # Each visible widget's box, relative to the grid.
  def boxes
    page.evaluate_script(<<~JS)
      (() => {
        const grid = document.getElementById("dashboard-grid").getBoundingClientRect()
        return [...document.querySelectorAll("article.widget:not([hidden])")].map((w) => {
          const r = w.getBoundingClientRect()
          return [w.dataset.widgetId, Math.round(r.left - grid.left), Math.round(r.top - grid.top), Math.round(r.width), Math.round(r.height)]
        })
      })()
    JS
  end

  def snapshots_animating
    page.evaluate_script("document.getAnimations().filter((a) => (a.effect?.pseudoElement || '').startsWith('::view-transition')).length")
  end

  def nothing_left_running
    expect(page).to have_no_css(".widget.is-landing")
    expect(page).to have_no_css(".metric [aria-hidden]", visible: :all)
    expect(snapshots_animating).to eq(0)
    expect(page.evaluate_script("document.documentElement.hasAttribute('data-flight')")).to be(false)
  end

  it "choreographs the morph: snapshots travel with transform and opacity only" do
    slow_motion(0.1)
    submit_goal(flagship)
    expect(page).to have_css("html[data-flight]")
    expect(page).to have_css("#dashboard-grid[data-state='moving']")

    animated = page.evaluate_script(<<~JS)
      [...new Set(document.getAnimations()
        // Ours: the choreography's own animations and this app's keyframes,
        // not the browser's built-in "-ua-" snapshot animations.
        .filter((a) => (a.effect?.pseudoElement || "").startsWith("::view-transition") && !(a.animationName || "").startsWith("-ua-"))
        .flatMap((a) => a.effect.getKeyframes().flatMap((frame) => Object.keys(frame))))]
        .filter((property) => !["offset", "easing", "composite", "computedOffset"].includes(property))
    JS
    expect(animated).not_to be_empty
    expect(animated - %w[transform opacity]).to be_empty
  end

  it "returns to the dashboard with every widget back in its original box" do
    original = boxes
    choose_goal("investigate_failures")
    expect(boxes).not_to eq(original)

    click_link "Dashboard"
    wait_for_goal("")
    expect(page).to have_css("article.widget", count: 20, visible: :visible)
    expect(boxes).to eq(original)
    expect(page).to have_no_css(".step-heading")
    nothing_left_running
  end

  it "ends cleanly when a new goal arrives in the middle of a morph" do
    slow_motion(0.1) # the first morph would now take about eight seconds
    submit_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-state='moving']")
    submit_goal(report) # interrupt it
    slow_motion(1)
    wait_for_goal(report)

    plan = plan_for_goal(report)
    expect(measured_layout).to eq(planned_layout(plan))
    expect(page.all("article.widget", visible: :visible).map { |w| w["data-widget-id"] }).to eq(plan.placements.map(&:widget_id))
    expect(page.all(".dock-chip").map { |chip| chip["data-widget-id"] }).to eq(plan.parked.map(&:widget_id))

    # No two visible widgets overlap, and none is stranded outside the grid.
    overlaps = page.evaluate_script(<<~JS)
      (() => {
        const grid = document.getElementById("dashboard-grid").getBoundingClientRect()
        const rects = [...document.querySelectorAll("article.widget:not([hidden])")].map((w) => w.getBoundingClientRect())
        const outside = rects.filter((r) => r.left < grid.left - 1 || r.right > grid.right + 1).length
        let overlapping = 0
        rects.forEach((a, i) => rects.slice(i + 1).forEach((b) => {
          if (a.left < b.right - 1 && b.left < a.right - 1 && a.top < b.bottom - 1 && b.top < a.bottom - 1) overlapping += 1
        }))
        return [outside, overlapping]
      })()
    JS
    expect(overlaps).to eq([ 0, 0 ])
    nothing_left_running
  end

  it "also ends cleanly when the return is interrupted by a new goal" do
    choose_goal("investigate_failures")
    slow_motion(0.1)
    page.execute_script("document.querySelector('.return-link').click()")
    expect(page).to have_css("#dashboard-grid[data-state='moving']")
    submit_goal(report)
    slow_motion(1)
    wait_for_goal(report)
    expect(measured_layout).to eq(planned_layout(plan_for_goal(report)))
    nothing_left_running
  end

  describe "counting figures" do
    it "lets screen readers hear only the final value while the display counts up" do
      final = find("#widget-kpi_failed .metric").text
      slow_motion(0.05)
      submit_goal(flagship)

      expect(page).to have_css("#widget-kpi_failed .metric [aria-hidden='true']", visible: :all)
      # The real value is there throughout, visually hidden; the changing digits are hidden from assistive technology.
      expect(find("#widget-kpi_failed .metric .sr-only", visible: :all).text(:all)).to eq(final)
      spoken = page.evaluate_script(<<~JS)
        [...document.querySelector("#widget-kpi_failed .metric").childNodes]
          .filter((node) => node.nodeType !== 1 || node.getAttribute("aria-hidden") !== "true")
          .map((node) => node.textContent).join("")
      JS
      expect(spoken).to eq(final)

      slow_motion(1)
      wait_for_goal(flagship)
      expect(page.evaluate_script("document.querySelector('#widget-kpi_failed .metric').innerHTML")).to eq(final)
    end

    it "counts only the large KPI figures" do
      slow_motion(0.05)
      submit_goal(flagship)
      expect(page).to have_css(".metric [aria-hidden='true']", visible: :all)
      # A counting figure is a visually hidden real value followed by the changing digits.
      parents = page.evaluate_script("[...document.querySelectorAll('.sr-only + [aria-hidden=\"true\"]')].filter((el) => el.closest('.widget')).map((el) => el.parentElement.className)")
      expect(parents).not_to be_empty
      expect(parents).to all(include("metric"))
    end

    it "leaves the live-region announcement unchanged" do
      submit_goal(flagship)
      expect(page).to have_css("[role='status'].sr-only", text: "Layout changed. 4 steps, 10 widgets. Step 1: Failed transactions.", visible: :all)
    end
  end

  # Chrome sends every pointer event to the page root while a view
  # transition runs, so the controller passes the click on itself and ends
  # the remaining motion. These are real pointer clicks, mid-morph.
  it "keeps controls clickable while widgets are still arriving" do
    slow_motion(0.05) # the morph now lasts well over ten seconds
    submit_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-state='moving']")

    # Real pointer input, part-way through, on controls that have only just appeared.
    click_at = ->(selector) { page.driver.browser.action.move_to(find(selector).native).click.perform }
    click_at.call(".step-button[data-step='cause']")
    expect(focused).to eq("step-cause")
    expect(page).to have_no_css("html[data-flight]") # the click ended the rest of the motion

    slow_motion(1)
    click_link "Dashboard"
    wait_for_goal("")
    slow_motion(0.05)
    submit_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-state='moving']")
    click_at.call("#widget-failed_transactions .widget-pin")
    expect(page).to have_css("#widget-failed_transactions .widget-pin[aria-pressed='true']")
  end

  describe "when motion is not wanted" do
    def choreographed_on(goal)
      submit_goal(goal)
      flown = page.evaluate_script("document.documentElement.hasAttribute('data-flight')")
      wait_for_goal(goal)
      flown
    end

    [ "Reduced motion", "Simplified" ].each do |profile|
      it "does not travel, count or draw in with the #{profile} profile" do
        choose_profile(profile)
        slow_motion(0.1)
        submit_goal(flagship)
        expect(page).to have_css(%(#dashboard-grid[data-goal="#{flagship}"]))
        expect(page.evaluate_script("document.documentElement.hasAttribute('data-flight')")).to be(false)
        expect(page).to have_no_css(".widget.is-landing")
        expect(page).to have_no_css(".metric [aria-hidden]", visible: :all)
        expect(page.evaluate_script("getComputedStyle(document.querySelector('.stepper li')).animationName")).to eq("none")
      end
    end

    it "does not travel, count or draw in when the system asks for reduced motion" do
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
      expect(choreographed_on(flagship)).to be(false)
      expect(page).to have_no_css(".metric [aria-hidden]", visible: :all)
    end

    it "keeps the full motion in the low-vision profile" do
      choose_profile("Low vision")
      slow_motion(0.1)
      submit_goal(flagship)
      expect(page).to have_css("html[data-flight]")
    end
  end
end
