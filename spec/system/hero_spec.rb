require "rails_helper"

# The first-visit hero: what it says, the still version when motion is not
# wanted, the hand-off into the first goal, and staying collapsed afterwards.
RSpec.describe "The first-visit hero", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }

  before do
    visit root_path
    wait_for_goal("")
  end

  after { slow_motion(1) }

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

  def snapshot_groups
    page.evaluate_script(<<~JS)
      document.getAnimations()
        .filter((a) => (a.effect?.pseudoElement || "").startsWith("::view-transition-group"))
        .map((a) => [a.effect.pseudoElement, a.effect.getKeyframes()[0].transform])
    JS
  end

  # The names of the keyframes running on an element, "none" if there are none.
  def animation_of(selector)
    page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).animationName")
  end

  it "says in plain words what Morph does, with the command bar and the suggested goals as the next step" do
    within(".hero") do
      expect(page).to have_css(".hero-line", text: "State your goal. This dashboard rebuilds itself around it.")
      expect(page).to have_css("#goal-input", visible: :visible)
      expect(page).to have_css("kbd", text: /Ctrl[[:space:]]K/)
      expect(page).to have_text(/or start with a suggested goal/i)
      expect(page.all(".chip").map(&:text)).to eq(SampleIntents::ALL.values.pluck(:goal_text))
    end
  end

  it "fits the first screen at 1440 by 900, with the real dashboard starting below it" do
    resize_window(1440, 900)
    visit root_path
    wait_for_goal("")
    facts = page.evaluate_script(<<~JS)
      (() => {
        const line = document.querySelector(".hero-line")
        const bottom = (selector) => document.querySelector(selector).getBoundingClientRect().bottom
        return {
          lines: Math.round(line.getBoundingClientRect().height / parseFloat(getComputedStyle(line).lineHeight)),
          chips: bottom(".hero .chip-list"), widget: document.querySelector("article.widget").getBoundingClientRect().top, window: innerHeight,
        }
      })()
    JS
    expect(facts["lines"]).to be <= 2
    expect(facts["chips"]).to be < facts["window"]
    expect(facts["widget"]).to be < facts["window"] - 80 # the first row of real widgets shows
  end

  describe "the scene" do
    it "is a miniature of the 20 widgets that moves with transform and opacity only" do
      expect(page).to have_css(".scene-cell", count: 20, visible: :all)
      expect(animation_of(".scene-cell")).to eq("scene-cell")
      properties = page.evaluate_script(<<~JS)
        [...new Set(document.getAnimations()
          .filter((a) => (a.animationName || "").startsWith("scene-"))
          .flatMap((a) => a.effect.getKeyframes().flatMap((frame) => Object.keys(frame))))]
          .filter((property) => !["offset", "easing", "composite", "computedOffset"].includes(property))
      JS
      expect(properties).to match_array(%w[transform opacity])
    end

    it "pauses on request, and by itself when it is off screen" do
      state = -> { page.evaluate_script("document.querySelector('.scene-cell').getAnimations()[0].playState") }
      expect(state.call).to eq("running")

      find(".scene-toggle").click
      expect(page).to have_css(".scene-toggle[aria-pressed='true']")
      expect(state.call).to eq("paused")
      find(".scene-toggle").click
      expect(state.call).to eq("running")

      page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
      expect(page).to have_css(".hero-scene[data-offscreen]")
      expect(state.call).to eq("paused")
    end
  end

  describe "the hand-off into the first goal" do
    it "flies miniatures into the real widgets and the command bar into the top bar, in one view transition" do
      rect = ->(selector) { page.evaluate_script("(() => { const r = document.querySelector('#{selector}').getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom] })()") }
      stage = rect.call(".scene-stage")
      sidebar = rect.call(".sidebar")
      slow_motion(0.1)
      # Put the scene on its "investigate" layout, where the table's miniature is in view.
      page.execute_script("document.getAnimations().filter((a) => (a.animationName || '').startsWith('scene-')).forEach((a) => { a.currentTime = 4500 })")
      submit_goal(flagship)
      expect(page).to have_css("html[data-flight]")
      expect(page).to have_css("#dashboard-grid[data-state='moving']")
      Timeout.timeout(10) { sleep 0.05 while snapshot_groups.empty? }
      groups = snapshot_groups.to_h

      take_off = ->(id) { groups.fetch("::view-transition-group(widget-#{id})").match(/translate\(([-\d.]+)px, ([-\d.]+)px\)/).captures.map(&:to_f) }
      # Every widget the goal shows first is already on screen or in the widget
      # library, so none needs its miniature: the table, in the library, flies
      # out of its entry in the sidebar...
      expect(stage[2]).to be > stage[0]
      x, y = take_off.call("failed_transactions")
      expect(x).to be_between(sidebar[0] - 1, sidebar[2])
      expect(y).to be_between(sidebar[1] - 1, sidebar[3])
      # ...and the command bar travels from the hero to the top bar in the same transition.
      expect(groups).to include("::view-transition-group(command)")

      # Everything the choreography animates is transform or opacity.
      properties = page.evaluate_script(<<~JS)
        [...new Set(document.getAnimations()
          .filter((a) => (a.effect?.pseudoElement || "").startsWith("::view-transition") && !(a.animationName || "").startsWith("-ua-"))
          .flatMap((a) => a.effect.getKeyframes().flatMap((frame) => Object.keys(frame))))]
          .filter((property) => !["offset", "easing", "composite", "computedOffset"].includes(property))
      JS
      expect(properties - %w[transform opacity]).to be_empty
    end

    it "lands on the planner's layout with the hero collapsed into the top bar and nothing left running" do
      choose_goal("investigate_failures")

      expect(measured_layout).to eq(planned_layout(plan_for_goal("investigate_failures")))
      expect(page).to have_no_css(".hero", visible: :visible)
      expect(page).to have_css(".workspace-bar #goal-input", visible: :visible)
      expect(find("#goal-input").value).to eq(flagship)
      expect(page.evaluate_script("document.getAnimations().filter((a) => (a.effect?.pseudoElement || '').startsWith('::view-transition')).length")).to eq(0)
      expect(page.evaluate_script("document.documentElement.hasAttribute('data-flight')")).to be(false)
      expect(page.evaluate_script("document.querySelector('.command-wrap').style.viewTransitionName")).to eq("")
    end

    it "takes off from the real widget, not the miniature, when the widget is already on screen" do
      on_screen = page.evaluate_script("(() => { const r = document.getElementById('widget-kpi_failed').getBoundingClientRect(); return [r.left, r.top, r.bottom < innerHeight] })()")
      expect(on_screen[2]).to be(true)
      slow_motion(0.1)
      submit_goal(flagship)
      expect(page).to have_css("#dashboard-grid[data-state='moving']")
      Timeout.timeout(10) { sleep 0.05 while snapshot_groups.empty? }
      start = snapshot_groups.to_h.fetch("::view-transition-group(widget-kpi_failed)")
      x, y = start.match(/translate\(([-\d.]+)px, ([-\d.]+)px\)/).captures.map(&:to_f)
      expect(x).to be_within(1).of(on_screen[0])
      expect(y).to be_within(1).of(on_screen[1])
    end
  end

  describe "when motion is not wanted" do
    def expect_still_hero
      expect(animation_of(".scene-cell")).to eq("none")
      expect(animation_of(".hero-mark .mark-cell")).to eq("none")
      expect(animation_of(".hero-line")).to eq("none")
      expect(page).to have_no_css(".scene-toggle", visible: :visible) # nothing to pause
      # A still composition: every card rests where the flagship layout puts it.
      resting = page.evaluate_script(<<~JS)
        (() => {
          const u = document.querySelector(".scene-stage").clientWidth / 12, v = u * 0.9
          return [...document.querySelectorAll(".scene-cell")].every((cell) => {
            const style = getComputedStyle(cell), at = new DOMMatrix(style.transform)
            const value = (name) => Number(cell.style.getPropertyValue(name))
            return Math.abs(at.e - u * value("--x1")) < 0.6 && Math.abs(at.f - v * value("--y1")) < 0.6 && Number(style.opacity) === value("--o1")
          })
        })()
      JS
      expect(resting).to be(true)
      expect(page).to have_css(".scene-name", text: flagship, visible: :visible)
    end

    [ "Reduced motion", "Simplified" ].each do |profile|
      it "is a still composition in the #{profile} profile, and a goal only cross-fades" do
        choose_profile(profile)
        expect_still_hero

        submit_goal(flagship)
        expect(page).to have_css(%(#dashboard-grid[data-goal="#{flagship}"]))
        expect(page.evaluate_script("document.documentElement.hasAttribute('data-flight')")).to be(false)
        wait_for_goal(flagship)
        expect(page).to have_no_css(".hero", visible: :visible)
      end
    end

    it "is a still composition when the system asks for reduced motion" do
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
      visit root_path
      wait_for_goal("")
      expect_still_hero
      submit_goal(flagship)
      expect(page).to have_css(%(#dashboard-grid[data-goal="#{flagship}"]))
      expect(page.evaluate_script("document.documentElement.hasAttribute('data-flight')")).to be(false)
    end
  end

  describe "after the first goal" do
    def expect_collapsed
      expect(page).to have_css(".dashboard.has-run")
      expect(page).to have_no_css(".hero-line", visible: :visible)
      expect(page).to have_no_css(".hero-scene", visible: :visible)
      expect(page).to have_css(".workspace-bar #goal-input", visible: :visible)
      expect(page).to have_css(".goal-chips .chip", count: SampleIntents::ALL.size, visible: :visible) # the suggested goals stay
    end

    it "stays collapsed on the dashboard, after a reload and on the next visit" do
      choose_goal("investigate_failures")
      click_link "Dashboard"
      wait_for_goal("")
      expect_collapsed

      visit root_path # rendered collapsed by the server, from the cookie
      wait_for_goal("")
      expect_collapsed
      expect(page.driver.browser.manage.cookie_named("morph_hero")[:value]).to eq("seen")
    end

    it "can be replayed from the About panel, without forgetting that it was seen" do
      choose_goal("investigate_failures")
      click_button "About"
      click_button "Replay the intro"

      wait_for_goal("")
      expect(page).to have_css(".hero .hero-line", visible: :visible)
      expect(page).to have_css(".hero #goal-input", visible: :visible)
      expect(page).to have_css(".hero-scene", visible: :visible)

      visit root_path
      wait_for_goal("")
      expect_collapsed
    end
  end
end
