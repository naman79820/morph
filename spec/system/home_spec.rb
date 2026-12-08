require "rails_helper"

# The home page: what it says, the scene, the still version when motion is
# not wanted, and the hand-off into the dashboard (a cross-document view
# transition from / to /app).
RSpec.describe "The home page", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }

  before do
    resize_window(1440, 900)
    visit root_path
    wait_for_entrance
  end

  after { slow_motion(1) }

  def slow_motion(rate)
    page.driver.browser.execute_cdp("Animation.enable")
    page.driver.browser.execute_cdp("Animation.setPlaybackRate", playbackRate: rate)
  end

  # The names of the keyframes running on an element, "none" if there are none.
  def animation_of(selector)
    page.evaluate_script("getComputedStyle(document.querySelector(#{selector.to_json})).animationName")
  end

  # Every animation on the transition's snapshots, with what it animates.
  # The browser's own blend mode on each image pair is a constant setting
  # for the cross-fade, not motion, so it is left out.
  def transition_animations
    page.evaluate_script(<<~JS)
      document.getAnimations()
        .filter((a) => (a.effect?.pseudoElement || "").startsWith("::view-transition") && !(a.animationName || "").startsWith("-ua-mix-blend-mode"))
        .map((a) => [a.effect.pseudoElement, [...new Set(a.effect.getKeyframes().flatMap((frame) => Object.keys(frame)))], a.animationName || ""])
    JS
  end

  # True once each snapshot's flight is the hand-off's own (transform only),
  # not the browser's default, which it replaces as the transition starts.
  def flights_ready?
    animations = transition_animations
    animations.any? { |pseudo, _, _| pseudo.start_with?("::view-transition-group(widget-") } &&
      animations.none? { |_, _, name| name.start_with?("-ua-view-transition-group-anim") }
  end

  it "says in plain words what Morph does, with the command bar and the suggested goals as the next step" do
    expect(page).to have_css("h1", text: "State your goal. The dashboard rebuilds itself around it.")
    expect(page).to have_css("#goal-input[role='combobox']", visible: :visible)
    expect(page).to have_text(/or start with a suggested goal/i)
    expect(page.all(".hero .chip").map(&:text)).to eq(SampleIntents::ALL.values.pluck(:goal_text))
    expect(page).to have_link("Open the dashboard", href: app_path)
    expect(page).to have_css(".synthetic-label", text: "Demo data")
  end

  it "fits the hero in the first screen at 1440 by 900" do
    facts = page.evaluate_script(<<~JS)
      (() => {
        const line = document.querySelector(".hero-line")
        return {
          lines: Math.round(line.getBoundingClientRect().height / parseFloat(getComputedStyle(line).lineHeight)),
          chips: document.querySelector(".hero .chip-list").getBoundingClientRect().bottom, window: innerHeight,
          overflow: document.documentElement.scrollWidth > innerWidth,
        }
      })()
    JS
    expect(facts["lines"]).to be <= 2
    expect(facts["chips"]).to be < facts["window"]
    expect(facts["overflow"]).to be(false)
  end

  it "takes a goal typed into its command bar to the dashboard" do
    fill_in "goal-input", with: flagship
    find("#goal-input").send_keys(:enter)
    wait_for_goal(flagship)
    expect(page).to have_current_path(app_path(goal: flagship))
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

  describe "the hand-off into the dashboard" do
    it "flies the miniatures into the real widgets and the command bar into the top bar, in one view transition" do
      slow_motion(0.1)
      click_link flagship
      expect(page).to have_css("html[data-arrival='handoff']")
      expect(page).to have_current_path(app_path(goal: flagship))
      Timeout.timeout(10) { sleep 0.05 until flights_ready? }
      animations = transition_animations
      expect(animations.map(&:first)).to include("::view-transition-group(command)")
      expect(animations.map(&:first).grep(/::view-transition-group\(widget-/)).not_to be_empty
      # Everything the hand-off animates is transform or opacity.
      properties = animations.flat_map { |_, keys, _| keys }.uniq - %w[offset easing composite computedOffset]
      expect(properties - %w[transform opacity]).to be_empty
    end

    it "lands on the planner's layout with nothing left running" do
      click_link flagship
      wait_for_goal(flagship)
      expect(page).to have_no_css("html[data-arrival]")
      expect(measured_layout).to eq(planned_layout(plan_for_goal("investigate_failures")))
      expect(page).to have_css(".workspace-bar #goal-input", visible: :visible)
      expect(find("#goal-input").value).to eq(flagship)
      expect(transition_animations).to be_empty
    end

    it "does not run between other pages: back to the home page is a plain navigation" do
      click_link "Open the dashboard"
      wait_for_goal("")
      expect(page).to have_no_css("html[data-arrival]") # the hand-off into the dashboard has finished
      slow_motion(0.1)
      click_button "About"
      click_link "See the introduction"
      expect(page).to have_current_path(root_path)
      expect(page).to have_no_css("html[data-arrival]")
      expect(transition_animations).to be_empty
    end
  end

  describe "when motion is not wanted" do
    def expect_still_scene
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

    def expect_plain_arrival
      slow_motion(0.1)
      click_link flagship
      expect(page).to have_css(%(#dashboard-grid[data-goal="#{flagship}"]))
      expect(page).to have_no_css("html[data-arrival]")
      expect(transition_animations).to be_empty
    end

    [ "Reduced motion", "Simplified" ].each do |profile|
      it "is a still composition in the #{profile} profile, and opens a goal without the hand-off" do
        visit app_path
        wait_for_goal("")
        choose_profile(profile)
        visit root_path
        expect_still_scene
        expect_plain_arrival
      end
    end

    it "is a still composition when the system asks for reduced motion" do
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
      visit root_path
      expect_still_scene
      expect_plain_arrival
    end
  end

  %w[light dark].each do |theme|
    it "passes the automated accessibility checks, #{theme} theme, at 1440 and 390 pixels" do
      page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
      expect(page).to be_axe_clean
      resize_window(390, 844)
      expect(page.evaluate_script("document.documentElement.scrollWidth > innerWidth")).to be(false)
      expect(page).to be_axe_clean
    end
  end
end
