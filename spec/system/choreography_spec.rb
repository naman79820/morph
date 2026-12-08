require "rails_helper"

# The morph's motion. These examples check what the choreography must never
# break: where things end up, what a screen reader hears, that the page
# stays clickable, and that an interrupted morph leaves nothing half-done.
RSpec.describe "The morph choreography", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }
  let(:report) { "Prepare yesterday's settlement report" }

  before do
    visit app_path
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
    Timeout.timeout(10) { sleep 0.05 until snapshots_animating.positive? } # the snapshots exist a moment after the DOM changes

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
    expect(page).to have_css("article.widget", count: 8, visible: :visible)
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
    expect(page.all(".dock-chip").map { |chip| chip["data-widget-id"] }).to eq(library_order(plan))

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
    let(:kaveri) { goal_text("investigate_kaveri") }
    let(:kaveri_failed) do
      Transaction.failed.upi.for_bank_codes("kaveri").between(DemoDataSupport::DEMO_DAY.in_time_zone, Demo.now).count.to_s
    end

    it "lets screen readers hear only the final value while the display counts from the old one" do
      before_goal = find("#widget-kpi_failed .metric").text
      expect(before_goal).not_to eq(kaveri_failed)
      slow_motion(0.2) # widget data is reloaded once the travel is over; the count then lasts a second and a half
      submit_goal(kaveri)

      expect(page).to have_css("#widget-kpi_failed.is-counting .metric [aria-hidden='true']", visible: :all, wait: 20)
      # The real value is there throughout, visually hidden; the changing digits are hidden from assistive technology.
      expect(find("#widget-kpi_failed .metric .sr-only", visible: :all).text(:all)).to eq(kaveri_failed)
      spoken = page.evaluate_script(<<~JS)
        [...document.querySelector("#widget-kpi_failed .metric .metric-num").childNodes]
          .filter((node) => node.nodeType !== 1 || node.getAttribute("aria-hidden") !== "true")
          .map((node) => node.textContent).join("")
      JS
      expect(spoken).to eq(kaveri_failed)
      # It counts from the value it had, never from zero or blank.
      showing = find("#widget-kpi_failed .metric [aria-hidden='true']", visible: :all).text(:all).to_i
      expect(showing).to be_between(kaveri_failed.to_i, before_goal.to_i)

      slow_motion(1)
      wait_for_goal(kaveri)
      expect(page.evaluate_script("document.querySelector('#widget-kpi_failed .metric .metric-num').innerHTML")).to eq(kaveri_failed)
    end

    it "counts only the large KPI figures" do
      slow_motion(0.2)
      submit_goal(kaveri)
      expect(page).to have_css(".metric [aria-hidden='true']", visible: :all, wait: 20)
      # A counting figure is a visually hidden real value followed by the changing digits.
      parents = page.evaluate_script("[...document.querySelectorAll('.sr-only + [aria-hidden=\"true\"]')].filter((el) => el.closest('.widget')).map((el) => el.parentElement.className)")
      expect(parents).not_to be_empty
      expect(parents).to all(include("metric"))
    end

    it "does not count a figure whose value has not changed" do
      slow_motion(0.1)
      submit_goal(flagship) # the same figures as the dashboard
      expect(page).to have_css("html[data-flight]")
      expect(page).to have_no_css(".is-counting")
      expect(page).to have_no_css(".metric [aria-hidden]", visible: :all)
    end

    it "does not count in the reduced-motion profile even when the value changes" do
      choose_profile("Reduced motion")
      submit_goal(kaveri)
      expect(page).to have_css("#widget-kpi_failed .metric", text: /\A#{kaveri_failed}\z/)
      expect(page).to have_no_css(".is-counting")
    end

    it "leaves the live-region announcement unchanged" do
      submit_goal(flagship)
      expect(page).to have_css("[role='status'].sr-only", text: "Layout changed. 4 steps, 10 widgets. Step 1: Failed transactions.", visible: :all)
    end
  end

  describe "widgets in flight" do
    # What is on screen at the start of the flagship morph and stays in the layout.
    def blank_state(widget_id)
      page.evaluate_script(<<~JS, widget_id)
        (() => {
          const widget = document.getElementById("widget-" + arguments[0])
          const cover = widget.querySelector(".kpi-spark, .chart-plot")
          return [widget.classList.contains("is-landing"), cover ? getComputedStyle(cover, "::after").content : "none"]
        })()
      JS
    end

    # Widgets inside the window right now.
    def on_screen
      page.evaluate_script("[...document.querySelectorAll('article.widget:not([hidden])')].filter((w) => { const r = w.getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight }).map((w) => w.dataset.widgetId)")
    end

    it "never travel blank: a widget that was already on screen keeps its charts uncovered" do
      seen = on_screen
      slow_motion(0.05)
      submit_goal(report) # the KPI tiles stay on screen and travel
      expect(page).to have_css("html[data-flight]")
      travelling = plan_for_goal(report).placements.map(&:widget_id) & seen
      expect(travelling).not_to be_empty
      travelling.each { |id| expect(blank_state(id)).to eq([ false, "none" ]), id }
    end

    it "draw in only when they were not on screen before" do
      seen = on_screen
      expect(seen).not_to include("failed_transactions") # it starts below the fold
      slow_motion(0.05)
      submit_goal(flagship)
      expect(page).to have_css("#widget-failed_transactions.is-landing")
      expect(page.all(".widget.is-landing", visible: :all).map { |w| w["data-widget-id"] } & seen).to be_empty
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
    click_at = ->(selector) { page.driver.browser.action.move_to(find(selector, wait: 20).native).click.perform }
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

  # The small motions outside the morph: a panel settling in, the
  # accessibility menu and a widget library group unfolding in the sidebar.
  describe "the small motions around the page" do
    # What is in motion just after something opens: the animations and
    # transitions running on it, and (for a folding box, whose own transition
    # the browser does not list) whether its height is still changing. Read
    # twice, 150 ms apart: a menu's entrance starts a frame after it opens.
    def in_motion(fold = nil)
      page.evaluate_async_script(<<~JS, fold)
        const [fold, done] = arguments
        const running = () => document.getAnimations()
          .filter((a) => a.playState === "running" && a.effect?.target?.matches("dialog, .profile-menu, .profile-options, .library-group"))
          .map((a) => a.animationName || a.transitionProperty)
        const box = fold && document.querySelector(fold)
        const before = box?.offsetHeight
        const first = running()
        setTimeout(() => done([...first, ...running(), ...(box && box.offsetHeight !== before ? ["height"] : [])]), 150)
      JS
    end

    # Opens a panel, the accessibility menu and folds a library group, slowed
    # down so that anything that moves is caught moving.
    def small_motions
      slow_motion(0.1)
      first(".sidebar button", text: "About").click
      moved = in_motion
      page.execute_script("document.querySelector('dialog.panel[open]').close()")
      find(".profile-summary").click
      moved += in_motion(".profile-menu")
      find(".profile-summary").click
      first(".library-group > summary").click
      (moved + in_motion(".library-group")).uniq
    end

    it "settles a panel in and unfolds the sidebar's menus" do
      expect(small_motions).to include("opacity", "transform", "menu-in", "height")
    end

    [ "Reduced motion", "Simplified" ].each do |profile|
      it "moves none of them with the #{profile} profile" do
        choose_profile(profile)
        expect(small_motions).to be_empty
      end
    end

    it "moves none of them when the system asks for reduced motion" do
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
      expect(small_motions).to be_empty
    end
  end
end
