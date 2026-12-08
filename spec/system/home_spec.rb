require "rails_helper"

# The home page: what it says, the scene, the still version when motion is
# not wanted, and the hand-off into the dashboard (a cross-document view
# transition from / to /app).
RSpec.describe "The home page", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }
  # What anything on the page may animate: translate and scale are the
  # individual transform properties, so transforms too.
  let(:composited) { %w[transform translate scale opacity] }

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

  # Every link and button, clicked in turn from a fresh home page: none may
  # leave a bare "#" (or "/#") at the end of the address.
  it "never puts a # in the address, whatever is clicked" do
    count = page.evaluate_script("document.querySelectorAll('a, button').length")
    expect(count).to be > 20
    count.times do |index|
      visit root_path
      label = page.evaluate_script(<<~JS)
        (() => {
          const element = document.querySelectorAll("a, button")[#{index}]
          element.click()
          return element.outerHTML.slice(0, 120)
        })()
      JS
      sleep 0.15
      expect(page.current_url).not_to include("#"), "clicking #{label} left #{page.current_url}"
    end
  end


  # The properties every running animation and transition on the page animates.
  def animated_properties
    page.evaluate_script(<<~JS)
      [...new Set(document.getAnimations().flatMap((a) =>
        a.transitionProperty ? [a.transitionProperty] : a.effect.getKeyframes().flatMap((frame) => Object.keys(frame))))]
        .filter((property) => !["offset", "easing", "composite", "computedOffset"].includes(property))
    JS
  end

  def hero_paused? = page.evaluate_script("document.querySelector('.hero').hasAttribute('data-paused')")

  describe "the hero's demonstration" do
    it "types a goal, shows the rules tier's tokens for it, then moves the miniature into the planner's layout" do
      expect(page).to have_css(".hero-scene .scene-cell", count: 20, visible: :all)
      expect(page).to have_css(".ghost-line[data-k='1'][data-on]", visible: :all)
      expect(page).to have_css(".token-set[data-k='1'][data-on] .suggest-token", text: "Investigate", wait: 5)
      expect(page).to have_css(".hero-stage[data-frame='1']", wait: 5)
      expect(page).to have_css(".scene-name[data-k='1']", text: flagship, visible: :visible)
      expect(find_by_id("goal-input").value).to eq("") # a picture over the field, never its value
      expect(animated_properties - composited).to be_empty
    end

    # The sets share one cell, as tall as the longest. A short set once
    # stretched its tokens to fill that cell, so they changed size from goal
    # to goal. Layout sizes are read (offset*), which the entrance's
    # transform does not touch.
    it "shows every goal's tokens at one height, level with their label, however many there are" do
      sets = page.evaluate_script(<<~JS)
        (() => {
          const label = document.querySelector(".reading-label")
          const middle = (box) => box.offsetTop + box.offsetHeight / 2
          return [...document.querySelectorAll(".token-set")].map((set) => {
            const tokens = [...set.querySelectorAll(".suggest-token")]
            return { count: tokens.length, heights: tokens.map((token) => token.offsetHeight),
                     off_level: Math.abs(middle(tokens[0]) - middle(label)) }
          })
        })()
      JS
      expect(sets.size).to eq(HeroScene::GOALS.size)
      expect(sets.pluck("count").uniq.size).to be > 1 # short sets and long ones
      heights = sets.flat_map { |set| set["heights"] }.uniq
      expect(heights.size).to eq(1)
      expect(heights.first).to be_between(24, 32)
      expect(sets.pluck("off_level")).to all(be < 1.5)
    end

    it "holds still with the pause button, on hover, off screen, and stops for good once the visitor types" do
      find(".scene-toggle").click
      expect(page).to have_css(".scene-toggle[aria-pressed='true']")
      expect(hero_paused?).to be(true)
      find(".scene-toggle").click
      find("h1").hover
      expect(hero_paused?).to be(false)

      find(".hero-stage").hover
      expect(hero_paused?).to be(true)
      find("h1").hover

      page.execute_script("window.scrollTo(0, document.body.scrollHeight)")
      expect(page).to have_css(".hero[data-paused]")
      page.execute_script("window.scrollTo(0, 0)")
      expect(page).to have_no_css(".hero[data-paused]")

      find_by_id("goal-input").send_keys("fai")
      find("h1").click # leave the field with text in it
      expect(page).to have_css(".hero[data-user][data-paused]")
      expect(page).to have_no_css(".ghost", visible: :visible)
    end
  end

  describe "below the hero" do
    it "lets the visitor scrub between the dashboard and the workspace, or choose either end" do
      page.execute_script("document.getElementById('before-and-after').scrollIntoView()")
      within("#before-and-after") do
        page.execute_script(<<~JS)
          const range = document.querySelector("#before-and-after .mini-range")
          range.value = 40; range.dispatchEvent(new Event("input", { bubbles: true }))
        JS
        expect(page).to have_css(".scene-stage[data-scrub]", visible: :all)
        expect(find(".mini-range")["aria-valuetext"]).to eq("40% of the way to the workspace")
        click_button "The workspace"
        expect(page).to have_css(".scene-stage[data-frame='1']:not([data-scrub])", visible: :all)
        expect(find(".mini-range").value).to eq("100")
        expect(find_button("The workspace")["aria-pressed"]).to eq("true")
      end
    end

    it "re-plans the miniature for each accessibility profile, cross-fading where the profile asks for no motion" do
      page.execute_script("document.getElementById('accessibility').scrollIntoView()")
      within("#accessibility") do
        click_button "Low vision"
        expect(page).to have_css(".scene-stage[data-frame='#{LayoutPlanner::PROFILES.index(:low_vision)}']", visible: :all)
        expect(page).to have_css(".mini-note", text: "6 widgets, larger")
        click_button "Simplified"
        expect(page).to have_css(".scene-stage[data-frame='#{LayoutPlanner::PROFILES.index(:simplified)}']:not([data-fade])", visible: :all)
        expect(page).to have_css(".mini-note", text: "the cause first")
        expect(find_button("Simplified")["aria-pressed"]).to eq("true")
      end
    end

    it "reveals sections and plays each figure once, as it scrolls into view" do
      expect(page).to have_css("html[data-reveal]")
      expect(page).to have_no_css("#how-it-works .home-steps > li[data-shown]")
      page.execute_script("document.getElementById('how-it-works').scrollIntoView()")
      expect(page).to have_css("#how-it-works .home-steps > li[data-shown]", count: 4)
      page.execute_script("document.getElementById('what-is-real').scrollIntoView()")
      expect(page).to have_css(".home-numbers[data-shown]")
      expect(animated_properties - composited).to be_empty
    end

    # The last cards sit just above the footer and can scroll no higher. In a
    # window as tall as the page they were never counted as seen, and stayed
    # blank.
    it "reveals the last cards on the page even in a window taller than the page" do
      resize_window(1440, 3600)
      visit root_path
      expect(page.evaluate_script("innerHeight >= document.documentElement.scrollHeight")).to be(true)
      expect(page).to have_css(".home-facts > li[data-shown]", count: 3)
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
      expect(animation_of(".hero-line .word")).to eq("none")
      expect(page).to have_no_css(".scene-toggle", visible: :visible) # nothing to pause
      # No typing, no reveals or tilt; the first goal's tokens are simply there.
      expect(page).to have_no_css(".ghost", visible: :visible)
      expect(page).to have_no_css(".ghost-line[data-on]", visible: :all)
      expect(page).to have_css(".token-set[data-k='1'] .suggest-token", text: "Investigate", visible: :visible)
      expect(page).to have_no_css("html[data-reveal]")
      sleep 2 # long enough for the demonstration to have started, were it going to
      expect(page).to have_css(".hero-stage[data-frame='0']", visible: :all)
      expect(page.evaluate_script("document.getAnimations().length")).to eq(0)
      # A still composition: every card rests where the flagship layout puts it.
      resting = page.evaluate_script(<<~JS)
        (() => {
          const u = document.querySelector(".hero-stage").clientWidth / 12, v = u * 0.9
          return [...document.querySelectorAll(".hero-stage .scene-cell")].every((cell) => {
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
