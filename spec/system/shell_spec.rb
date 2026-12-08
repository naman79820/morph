require "rails_helper"

# The app shell: the sidebar (and its icon rail and phone drawer), the top
# bar, and where the command bar can be opened from.
RSpec.describe "The app shell", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }

  def open_at(width, height = 900)
    resize_window(width, height)
    visit app_path
    wait_for_goal("")
  end

  def rail? = page.evaluate_script("document.documentElement.dataset.rail === 'collapsed'")

  describe "the sidebar on a wide window" do
    before { open_at(1440) }

    it "holds the mark, the command trigger, the dashboard, the settings, and the steps of a goal" do
      within(".sidebar") do
        expect(page).to have_css(".brand", text: "Morph")
        expect(page).to have_button(text: /State a goal\s*Ctrl[[:space:]]K/)
        expect(page).to have_link("Dashboard")
        expect(page).to have_button("Time a task")
        expect(page).to have_button("About")
        expect(page).to have_select("Accessibility")
        expect(page).to have_button("Theme")
        expect(page).to have_no_css(".stepper li", visible: :visible) # no goal, no steps
        expect(page).to have_css("#widget-library .library-total", text: "12", visible: :visible)
      end

      choose_goal("investigate_failures")
      within(".sidebar") do
        expect(page.all(".stepper .step-title").map(&:text)).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
        find(".step-button[data-step='cause']").click
      end
      expect(focused).to eq("step-cause")
      expect(page).to have_css(".sidebar .step-button[data-step='cause'][aria-current='step']")
      expect(page).to have_no_css(".sidebar .recent-goals", visible: :visible) # the steps take its place

      click_link "Dashboard"
      wait_for_goal("")
      within(".sidebar .recent-list") { expect(page).to have_button(flagship) } # a recent goal, one click away
      expect(page).to have_no_css(".steps-hint", visible: :visible)
    end

    it "brings a widget back from the library and moves one into it" do
      within("#widget-library") { click_button "Top merchants" }
      wait_for_goal("")
      expect(page).to have_css("#widget-top_merchants", visible: :visible)
      expect(page).to have_css("#widget-library .library-total", text: "11")

      click_button "Dismiss Alerts"
      wait_for_goal("")
      expect(page).to have_css("#widget-library .dock-chip[data-widget-id='alerts']")
      expect(the_visitor.feedback_for(:dashboard)).to include(dismissed: [ "alerts" ], pinned: [ "top_merchants" ])
    end

    it "opens the command bar from the sidebar trigger" do
      choose_goal("investigate_failures")
      click_button "State a goal"
      expect(focused).to eq("goal-input")
    end

    it "collapses to an icon rail on request, remembers it, and keeps the desktop plan" do
      expect(rail?).to be(false)
      choose_goal("investigate_failures")
      click_button "Collapse sidebar"
      expect(rail?).to be(true)
      expect(page.evaluate_script("document.querySelector('.sidebar').getBoundingClientRect().width")).to be <= 64
      expect(page).to have_css("#dashboard-grid[data-viewport='desktop'][data-state='idle']")

      visit current_url
      wait_for_goal(flagship)
      expect(rail?).to be(true)
      click_button "Expand sidebar"
      expect(rail?).to be(false)
    end

    it "makes room for the docked inspector by collapsing, and comes back when it closes" do
      choose_goal("investigate_failures")
      click_button "Why this layout"
      expect(page).to have_css("dialog.inspector[open]")
      expect(rail?).to be(true)
      expect(page).to have_css("#dashboard-grid[data-viewport='tablet'][data-state='idle']")

      click_button "Close"
      expect(rail?).to be(false)
      expect(page).to have_css("#dashboard-grid[data-viewport='desktop'][data-state='idle']")
    end
  end

  describe "the icon rail" do
    before do
      open_at(1280)
      choose_goal("investigate_failures")
    end

    # Every control in the rail: its accessible name, and whether its
    # tooltip shows while it has keyboard focus.
    def rail_controls
      page.evaluate_script(<<~JS)
        (async () => {
          // The library's entries sit inert under its icon in the rail: out of reach until it opens.
          // The logo links home as logos do, named "Morph home" (brand_spec.rb), with no tooltip.
          const controls = [...document.querySelectorAll(".sidebar :is(a, button, select)")].filter((el) => el.getClientRects().length > 0 && !el.closest("[inert]") && !el.matches(".brand"))
          const facts = []
          for (const control of controls) {
            control.focus()
            await new Promise((resolve) => setTimeout(resolve, 220)) // the tooltip fades in
            const holder = control.closest(".side-item, .step-button") || control
            const tip = holder.querySelector(".side-text, .step-title")
            const style = tip && getComputedStyle(tip)
            const name = control.tagName === "SELECT" ? control.labels[0].querySelector(".side-text").textContent : (control.textContent || "")
            facts.push({ name: name.replace(/\\s+/g, " ").trim(), tip: tip ? tip.textContent.replace(/\\s+/g, " ").trim() : "", shown: Boolean(tip) && style.opacity === "1" && tip.getBoundingClientRect().left >= holder.getBoundingClientRect().right })
          }
          return facts
        })()
      JS
    end

    it "is used automatically where the full sidebar would cost the grid its desktop plan" do
      expect(rail?).to be(true)
      expect(page).to have_css("#dashboard-grid[data-viewport='desktop']")
    end

    it "expands as an overlay with labels, without moving or re-planning the page, and closes on Escape or a click outside" do
      grid = "document.getElementById('dashboard-grid').getBoundingClientRect().width"
      width = page.evaluate_script(grid)

      click_button "Expand sidebar"
      expect(rail?).to be(false)
      within(".sidebar") do
        expect(page).to have_css(".side-text", text: "Time a task", visible: :visible)
        expect(page).to have_css(".step-title", text: "Root cause", visible: :visible)
        expect(page).to have_css(".brand-name", text: "Morph", visible: :visible)
      end
      expect(page.evaluate_script("document.querySelector('.sidebar').getBoundingClientRect().width")).to be >= 220
      expect(page.evaluate_script("getComputedStyle(document.querySelector('.sidebar')).position")).to eq("fixed")
      expect(page.evaluate_script(grid)).to eq(width) # the page under it did not move
      expect(page).to have_css("#dashboard-grid[data-viewport='desktop'][data-state='idle']")

      press(:escape)
      expect(rail?).to be(true)
      expect(page).to have_css("#dashboard-grid[data-mode='intent']") # Escape closed the overlay, not the goal

      click_button "Expand sidebar"
      page.execute_script("document.querySelector('.scrim').click()")
      expect(rail?).to be(true)
    end

    it "closes the overlay when a step is chosen from it" do
      click_button "Expand sidebar"
      within(".sidebar") { click_button "Related events" }
      expect(rail?).to be(true)
      expect(focused).to eq("step-context")
    end

    it "gives every icon an accessible name and a tooltip that shows on keyboard focus" do
      controls = rail_controls
      names = controls.pluck("name")
      [ "State a goal Ctrl K", "Dashboard", "Failed transactions", "Root cause", "Related events", "Resolution",
        "Widget library", "Time a task", "About", "Accessibility", "Theme: Light" ].each { |label| expect(names).to include(a_string_including(label)) }
      controls.each do |control|
        expect(control["name"]).not_to be_empty
        expect(control["name"]).to include(control["tip"].split(" Ctrl").first), control["name"] # the tooltip is the control's own name
        expect(control["shown"]).to be(true), "#{control['name']}: tooltip not shown on focus"
      end
    end

    it "shows the tooltip on hover too" do
      find(".sidebar .timer-open").hover
      expect(page).to have_css(".sidebar .timer-open .side-text", text: "Time a task", visible: :visible)
      opacity = "getComputedStyle(document.querySelector('.sidebar .timer-open .side-text')).opacity"
      Timeout.timeout(3) { sleep 0.05 until page.evaluate_script(opacity) == "1" }
    end
  end

  describe "the top bar at 1280 pixels" do
    before { open_at(1280) }

    # True when the bar's first row is a single line with nothing cut off or spilling out.
    def one_tidy_row
      page.evaluate_script(<<~JS)
        (() => {
          const bar = document.querySelector(".workspace-bar"), row = bar.querySelector(".bar-row")
          const boxes = [...row.querySelectorAll(":scope > *, .command-wrap")].map((el) => el.getBoundingClientRect()).filter((r) => r.width > 0)
          const tops = boxes.map((r) => Math.round(r.top + r.height / 2))
          const tokens = bar.querySelector(".understanding")
          return {
            oneLine: Math.max(...tops) - Math.min(...tops) <= 2,
            inside: boxes.every((r) => r.left >= row.getBoundingClientRect().left - 1 && r.right <= row.getBoundingClientRect().right + 1),
            noOverflow: row.scrollWidth <= row.clientWidth && bar.scrollWidth <= bar.clientWidth && document.documentElement.scrollWidth <= innerWidth,
            tokensOneLine: !tokens || tokens.children.length === 0 || new Set([...tokens.children].map((el) => Math.round(el.getBoundingClientRect().top + el.getBoundingClientRect().height / 2))).size === 1,
            tokensInside: !tokens || tokens.scrollWidth <= tokens.clientWidth + 1,
          }
        })()
      JS
    end

    it "does not wrap or overflow on the first visit, on the dashboard, or for any suggested goal" do
      tidy = { "oneLine" => true, "inside" => true, "noOverflow" => true, "tokensOneLine" => true, "tokensInside" => true }
      expect(one_tidy_row).to eq(tidy), "first visit"

      SampleIntents::ALL.each_key do |name|
        choose_goal(name) if page.has_link?(goal_text(name), wait: 0)
        unless page.has_css?(%(#dashboard-grid[data-goal="#{goal_text(name)}"]), wait: 0)
          fill_in "goal-input", with: goal_text(name)
          find("#goal-input").send_keys(:enter)
          wait_for_goal(name)
        end
        expect(one_tidy_row).to eq(tidy), name
      end

      click_link "Dashboard"
      wait_for_goal("")
      expect(one_tidy_row).to eq(tidy), "dashboard after a goal"
    end

    it "keeps the synthetic-data label and the demo day in view" do
      within(".workspace-bar") do
        expect(page).to have_css(".synthetic-label", text: "Demo data", visible: :visible)
        expect(page).to have_css(".demo-day", text: "3 Dec 2026", visible: :visible)
      end
    end
  end

  describe "the Ctrl K hint" do
    it "is shown wherever the command bar can be opened" do
      open_at(1440)
      expect(page).to have_css(".workspace-bar .command-hint", text: /Ctrl[[:space:]]K/, visible: :visible) # the top bar
      expect(page).to have_css(".sidebar .side-command kbd", text: /Ctrl[[:space:]]K/, visible: :visible)  # the sidebar trigger

      choose_goal("investigate_failures")
      expect(page).to have_css(".workspace-bar .command-hint", text: /Ctrl[[:space:]]K/, visible: :visible) # and with a goal

      press_with_control("k")
      expect(focused).to eq("goal-input")
    end

    it "is in the drawer and beside the field on a phone" do
      open_at(390, 844)
      expect(page).to have_css(".workspace-bar .command-hint", text: /Ctrl[[:space:]]K/, visible: :visible)
      click_button "Menu"
      expect(page).to have_css(".sidebar .side-command kbd", text: /Ctrl[[:space:]]K/, visible: :visible)
    end
  end

  describe "the drawer on a phone" do
    before do
      open_at(390, 844)
      choose_goal("investigate_failures")
    end

    it "opens from the menu button, takes focus, and closes on Escape with focus back on the button" do
      expect(page).to have_no_css(".sidebar", visible: :visible)
      click_button "Menu"
      expect(page).to have_css(".sidebar", visible: :visible)
      expect(page).to have_css(".menu-button[aria-expanded='true']")
      expect(page.evaluate_script("document.activeElement.closest('.sidebar') !== null")).to be(true)

      press(:escape)
      expect(page).to have_no_css(".sidebar", visible: :visible)
      expect(page).to have_css("#dashboard-grid[data-mode='intent']") # Escape closed the drawer, not the goal
      expect(focused("className")).to include("menu-button")
    end

    it "lists the steps, jumps to one and closes" do
      click_button "Menu"
      within(".sidebar") { click_button "Related events" }
      expect(page).to have_no_css(".sidebar", visible: :visible)
      expect(page).to have_css("[role='status'].sr-only", text: "Step 3 of 4: Related events.", visible: :all)
    end

    it "shows the data labels above the bar" do
      expect(page).to have_css(".phone-head .synthetic-label", visible: :visible)
    end
  end
end
