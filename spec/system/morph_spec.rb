require "rails_helper"

RSpec.describe "Morphing the dashboard into a goal workspace", type: :system do
  include_context "with demo data"

  let(:flagship) { "investigate_failures" }

  # The whole flow runs twice: with the View Transitions API, and with it
  # removed, where the plan must simply be applied at once.
  { "with view transitions" => true, "without startViewTransition" => false }.each do |label, transitions|
    context label do
      before do
        visit app_path
        wait_for_goal("")
        page.execute_script("document.startViewTransition = undefined") unless transitions
      end

      it "runs #{transitions ? 'with' : 'without'} the View Transitions API in this browser" do
        expect(page.evaluate_script("typeof document.startViewTransition")).to eq(transitions ? "function" : "undefined")
      end

      it "places every widget where the plan says after choosing the flagship goal" do
        choose_goal(flagship)
        plan = plan_for_goal(flagship)

        expect(measured_layout).to eq(planned_layout(plan))
        expect(page.all(".step-heading .step-title").map(&:text)).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
        expect(page.all(".step-heading .step-number").map(&:text)).to eq(%w[1 2 3 4])
        expect(page.all(".stepper .step-title").map(&:text)).to eq(plan.steps.map(&:title))
        expect(URI.decode_www_form(URI(current_url).query)).to eq([ [ "goal", goal_text(flagship) ] ])
      end

      it "puts parked widgets in the widget library, grouped by area, each with its reason on hover and on focus" do
        choose_goal(flagship)
        plan = plan_for_goal(flagship)

        expect(page.all(".dock-chip").map { |chip| chip["data-widget-id"] }).to eq(library_order(plan))
        expect(find("#widget-library .library-total").text).to eq(plan.parked.size.to_s)
        expect(page).to have_no_css("#widget-settlement_batches", visible: :visible)
        expect(page).to have_css("#widget-settlement_batches", visible: :hidden)

        chip = find(".dock-chip[data-widget-id='settlement_batches']")
        expect(page).to have_no_css("#dock-reason-settlement_batches", visible: :visible)
        chip.hover
        expect(page).to have_css("#dock-reason-settlement_batches", visible: :visible, text: "Not needed for investigating")
        find(".dock-chip[data-widget-id='refund_queue']").send_keys(:tab) # moves focus on, proving focus alone shows it
        expect(page.evaluate_script("document.activeElement.getAttribute('aria-describedby')")).to start_with("dock-reason-")
      end

      it "restores a parked widget from the widget library by re-planning with it pinned" do
        choose_goal(flagship)
        before_restore = measured_layout

        find(".dock-chip[data-widget-id='latency_percentiles']").click
        expect(page).to have_css("#widget-latency_percentiles", visible: :visible)
        wait_for_goal(flagship)

        expect(page).to have_no_css(".dock-chip[data-widget-id='latency_percentiles']")
        expect(measured_layout).not_to eq(before_restore)
        expect(the_visitor.feedback_for(:investigate)).to include(pinned: [ "latency_percentiles" ], weights: { "latency_percentiles" => 1.15 })
        expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship, visitor: the_visitor)))
        expect(page.evaluate_script("document.activeElement.id")).to eq("widget-latency_percentiles")
      end

      it "dismisses a placed widget into the widget library by re-planning without it" do
        choose_goal(flagship)

        click_button "Dismiss Failed transactions"
        expect(page).to have_css(".dock-chip[data-widget-id='failed_transactions']")
        wait_for_goal(flagship)

        expect(page).to have_no_css("#widget-failed_transactions", visible: :visible)
        expect(page).to have_css("#dock-reason-failed_transactions", visible: :all, text: "You dismissed this for this kind of task")
        expect(the_visitor.feedback_for(:investigate)).to include(dismissed: [ "failed_transactions" ], weights: { "failed_transactions" => 0.85 })
        expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship, visitor: the_visitor)))
        expect(page.first(".step-heading .step-title").text).not_to eq("Failed transactions")
      end

      it "returns to the dashboard from the control and from the Escape key" do
        choose_goal(flagship)
        click_link "Dashboard"
        wait_for_goal("")
        overview = overview_plan
        expect(page).to have_css("article.widget", count: 8, visible: :visible)
        expect(page).to have_no_css(".step-heading")
        expect(page).to have_current_path("/app")
        expect(page.all("article.widget").map { |w| w["data-widget-id"] }).to eq(overview.placements.map(&:widget_id))
        expect(page.all(".dock-chip").map { |chip| chip["data-widget-id"] }).to eq(library_order(overview))
        expect(measured_layout).to eq(planned_layout(overview))

        choose_goal("settlement_report")
        find("body").send_keys(:escape)
        wait_for_goal("")
        expect(page).to have_css("article.widget", count: 8, visible: :visible)
      end
    end
  end

  it "keeps the goal on reload, rendered by the server" do
    visit app_path
    choose_goal(flagship)
    visit current_url

    wait_for_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-mode='intent']")
    expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship)))
    expect(page).to have_css(".dock-chip", count: 10)
    expect(find("#goal-input").value).to eq("Investigate today's failed transactions")
  end

  it "follows the browser's back and forward buttons" do
    visit app_path
    choose_goal(flagship)
    choose_goal_from_dashboard = lambda do |name|
      click_link "Dashboard"
      wait_for_goal("")
      choose_goal(name)
    end
    choose_goal_from_dashboard.call("settlement_report")

    page.go_back
    wait_for_goal("")
    page.go_back
    wait_for_goal(flagship)
    expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship)))
    page.go_forward
    wait_for_goal("")
    page.go_forward
    wait_for_goal("settlement_report")
    expect(page.first(".step-heading .step-title").text).to eq("Settlement batch")
  end

  it "reloads placed widgets for the goal's entities once the move is done" do
    visit app_path
    choose_goal("investigate_kaveri")

    within("#widget-failed_transactions") do
      key = DashboardContext.key_for(understood(goal_text("investigate_kaveri")).intent)
      expect(page).to have_css("turbo-frame[data-context='#{key}']")
      banks = all("tbody tr td:nth-child(4)").map(&:text).uniq
      expect(banks).to eq([ "Kaveri" ])
    end
    kaveri_upi_failed = Transaction.failed.upi.for_bank_codes("kaveri").between(DemoDataSupport::DEMO_DAY.in_time_zone, Demo.now).count
    expect(find("#widget-kpi_failed .metric").text).to eq(kaveri_upi_failed.to_s)

    click_link "Dashboard"
    wait_for_goal("")
    # The overview's widgets reload for the dashboard; the table, now in the library, waits until it is shown.
    expect(page).to have_css("#widget-kpi_failed turbo-frame[data-context='dashboard']")
    expect(find("#widget-kpi_failed .metric").text).to eq(Transaction.failed.between(DemoDataSupport::DEMO_DAY.in_time_zone, Demo.now).count.to_s)
  end

  it "does not move widgets while their data reloads" do
    visit app_path
    choose_goal("investigate_kaveri")
    expect(measured_layout).to eq(planned_layout(plan_for_goal("investigate_kaveri")))
  end

  it "moves focus and scroll to a step chosen in the step navigation" do
    visit app_path
    choose_goal(flagship)

    click_button "Root cause"
    expect(page.evaluate_script("document.activeElement.id")).to eq("step-cause")
    expect(page).to have_css(".step-button[aria-current='step']", text: "Root cause")
    in_view = "(() => { const r = document.getElementById('step-cause').getBoundingClientRect(); return r.top >= 0 && r.bottom <= window.innerHeight })()"
    expect(page).to have_css("#step-cause") # let the smooth scroll settle
    sleep 0.6
    expect(page.evaluate_script(in_view)).to be(true)
  end

  it "re-plans for the new viewport when the window crosses a breakpoint" do
    visit app_path
    choose_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-viewport='desktop']")

    # A desktop window made narrow: one column, but still every step in one
    # scroll, because it is used with a mouse (a phone is stepped).
    resize_window(390)
    expect(page).to have_css("#dashboard-grid[data-viewport='phone'][data-flow='scroll'][data-state='idle']")
    narrow = plan_for_goal(flagship, viewport: :phone, device: :pointer)
    expect(measured_layout).to eq(planned_layout(narrow))
    expect(page).to have_css("article.widget", count: narrow.placements.size, visible: :visible)

    resize_window(900)
    expect(page).to have_css("#dashboard-grid[data-viewport='tablet'][data-state='idle']")
    expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship, viewport: :tablet)))
  end

  it "renders a reloaded goal for the viewport and device the browser last reported" do
    emulate_phone
    visit app_path
    choose_goal(flagship)
    visit current_url
    expect(page).to have_css("#dashboard-grid[data-viewport='phone'][data-flow='stepped']")
    expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship, viewport: :phone, device: :touch)))
  end

  it "leaves chips scrolled out of the library out of the flight, so nothing flies over the sidebar" do
    resize_window(1440, 700)
    visit app_path
    choose_goal(flagship)
    # For each chip: is its middle inside the library's scroll box, and what is its transition name?
    chips = page.evaluate_script(<<~JS)
      (() => {
        const list = document.querySelector("[data-morph-target~='dockList']")
        let top = 0, bottom = innerHeight
        for (let node = list; node && node !== document.body; node = node.parentElement) {
          if (getComputedStyle(node).overflowY === "visible") continue
          const box = node.getBoundingClientRect(); top = Math.max(top, box.top); bottom = Math.min(bottom, box.bottom)
        }
        return [...list.querySelectorAll(".dock-chip")].map((chip) => {
          const box = chip.getBoundingClientRect(), middle = box.top + box.height / 2
          return [middle >= top && middle <= bottom, chip.style.viewTransitionName, chip.dataset.widgetId]
        })
      })()
    JS
    hidden, shown = chips.partition { |inside, _, _| !inside }

    expect(hidden).not_to be_empty
    expect(hidden.map { |_, name, _| name }).to all(eq("none"))
    expect(shown.map { |_, name, id| name == "widget-#{id}" }).to all(be(true))
  end

  it "still works with reduced motion requested" do
    visit app_path
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" } ])
    expect(page.evaluate_script("matchMedia('(prefers-reduced-motion: reduce)').matches")).to be(true)
    choose_goal(flagship)
    expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship)))
    # With reduced motion the moving boxes have no animation at all.
    rule = "[...document.styleSheets].flatMap(s => [...s.cssRules]).filter(r => r.media && r.media.mediaText.includes('prefers-reduced-motion')).map(r => r.cssText).join(' ')"
    expect(page.evaluate_script(rule)).to match(/::view-transition-group\(\*\) \{ animation: [^}]*none; \}/)
  end
end
