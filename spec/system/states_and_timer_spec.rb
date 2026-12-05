require "rails_helper"

RSpec.describe "States, the about panel and the task timer", type: :system do
  include_context "with demo data"

  let(:flagship) { "Investigate today's failed transactions" }

  before do
    visit root_path
    wait_for_goal("")
  end

  describe "a widget whose reload fails" do
    def break_widget(id)
      page.execute_script("document.getElementById('widget-body-#{id}').src = '/widgets/no-such-widget'")
    end

    it "shows an error in its own box, leaves the rest alone, and recovers on Try again" do
      figure = find("#widget-kpi_failed .metric").text
      break_widget("kpi_failed")

      within("#widget-kpi_failed") do
        expect(page).to have_css("turbo-frame[data-state='error'] [role='alert']", text: "This widget could not load")
        expect(page).to have_no_css(".metric")
      end
      expect(page).to have_css("#widget-kpi_success_rate .metric") # the others are untouched
      expect(page).to have_current_path(root_path)

      within("#widget-kpi_failed") { click_button "Try again" }
      expect(page).to have_css("#widget-kpi_failed turbo-frame[data-state='ready'] .metric", text: figure)
    end

    it "marks a widget that is loading" do
      loading = page.evaluate_script(<<~JS)
        (() => {
          const frame = document.getElementById("widget-body-kpi_failed")
          frame.setAttribute("busy", "") // what Turbo sets while it fetches
          const label = getComputedStyle(frame, "::before").content
          frame.removeAttribute("busy")
          return label
        })()
      JS
      expect(loading).to include("Loading")
    end
  end

  describe "when the planner cannot be reached" do
    def fail_morph_with(script)
      page.execute_script("window.realFetch = window.fetch; window.fetch = (url, options) => String(url).includes('/morph') ? #{script} : window.realFetch(url, options)")
    end

    it "keeps the layout on screen, says so, and works again on the next try" do
      fail_morph_with("Promise.reject(new TypeError('offline'))")
      type_goal(flagship)
      expect(page).to have_css(".engine-message[data-kind='error']", text: "Could not work out a layout just now")
      expect(page).to have_css("#dashboard-grid[data-mode='dashboard'][data-state='idle']")
      expect(page).to have_css("article.widget", count: 20, visible: :visible)

      page.execute_script("window.fetch = window.realFetch")
      find("#goal-input").send_keys(:enter)
      wait_for_goal(flagship)
      expect(page).to have_no_css(".engine-message[data-kind='error']")
    end

    it "explains a rejected request" do
      fail_morph_with("Promise.resolve(new Response(JSON.stringify({ errors: ['too many requests, try again in a minute'] }), { status: 429 }))")
      type_goal(flagship)
      expect(page).to have_css(".engine-message[data-kind='error']", text: "too many requests")
    end
  end

  it "says so when a goal is not understood, and changes nothing" do
    type_goal("zzzz qqqq")
    expect(page).to have_css(".engine-message", text: /\S/)
    expect(page).to have_css("#dashboard-grid[data-mode='dashboard'][data-state='idle']")
  end

  describe "the about panel" do
    it "explains the problem, how Morph works in four steps, and what is synthetic or simulated" do
      click_button "About"
      within("dialog.about-panel[open]") do
        expect(page).to have_css("h2", text: "About Morph")
        expect(page).to have_css("h3", text: /the problem/i)
        expect(page).to have_css(".about-steps li", count: 4)
        expect(page).to have_text("All data is synthetic.")
        expect(page).to have_text("The alert is a simulation.")
        expect(page).to have_text("Resolution actions are simulated.")
        click_button "Close"
      end
      expect(page).to have_no_css("dialog.about-panel[open]")
    end
  end

  describe "the task timer" do
    def answer(bank, method)
      within(".timer-strip") do
        click_button "Root cause found"
        select bank, from: "Bank"
        select method, from: "Payment method"
        click_button "Save run"
      end
    end

    it "starts with no results at all" do
      click_button "Time a task"
      within("dialog.timer-panel[open]") { expect(page).to have_text("No runs recorded yet") }
      expect(TimerRun.count).to eq(0)
    end

    it "times a run on the static dashboard: clicks and seconds until the root cause is marked" do
      click_button "Time a task"
      click_button "Start on the static dashboard"

      expect(page).to have_css("html[data-timing='dashboard']")
      expect(page).to have_css(".timer-strip", text: /Timing\s*Static dashboard/i)
      # Nothing can morph: no command bar, no suggested goals, no alert.
      expect(page).to have_no_css("#goal-input, .chip, .simulate-alert, .side-command", visible: :visible)
      expect(page).to have_css(".workspace-bar .synthetic-label", visible: :visible) # the data label stays
      expect(page).to have_css(".timer-strip", text: "0 clicks")

      find("#widget-alerts .widget-title").click
      find("#widget-bank_health .widget-title").click
      expect(page).to have_css(".timer-strip", text: "2 clicks")
      sleep 1.1

      answer("Kaveri Bank", "UPI")
      within("dialog.timer-panel[open]") do
        expect(page).to have_css(".timer-status", text: /Recorded: \d+\.\d s and 2 clicks\. That is the planted cause\./)
        expect(page).to have_css("tr[data-mode='dashboard'] td:nth-child(2)", text: "1")
        expect(page).to have_css(".timer-runs tbody tr", count: 1)
      end
      expect(page).to have_no_css("html[data-timing]")
      expect(page).to have_css("#goal-input", visible: :visible)

      run = TimerRun.sole
      expect(run).to have_attributes(mode: "dashboard", clicks: 2, correct: true, viewport: "desktop")
      expect(run.duration_ms).to be_between(1_100, 20_000)
      expect(run.visitor).to eq(the_visitor)
    end

    it "times a run in the morphed workspace, stating the goal itself as the first click" do
      click_button "Time a task"
      click_button "Start in the morphed workspace"

      expect(page).to have_css(".timer-strip", text: /Timing\s*Morphed workspace/i)
      wait_for_goal(flagship)
      expect(page).to have_css(".timer-strip", text: "1 click")
      find(".step-button[data-step='cause']").click # a step in the workspace's own navigation
      expect(page).to have_css(".timer-strip", text: "2 clicks")

      answer("Lotus Bank", "Cards")
      within("dialog.timer-panel[open]") do
        expect(page).to have_css(".timer-status", text: "not the planted cause")
        expect(page).to have_text("Not the cause")
      end
      expect(TimerRun.sole).to have_attributes(mode: "workspace", clicks: 2, correct: false)
    end

    it "makes a second run quick, starts it from the dashboard, and compares the modes" do
      click_button "Time a task"
      click_button "Start in the morphed workspace"
      wait_for_goal(flagship)
      answer("Kaveri Bank", "UPI")

      # The panel is open again with the start buttons: one click repeats.
      within("dialog.timer-panel[open]") { click_button "Start on the static dashboard" }
      expect(page).to have_css("html[data-timing='dashboard']")
      expect(page).to have_css("#dashboard-grid[data-mode='dashboard'][data-goal='']")
      answer("Kaveri Bank", "UPI")

      within("dialog.timer-panel[open]") do
        expect(page).to have_css(".timer-compare", text: /On these runs the morphed workspace was/)
        expect(page).to have_css(".timer-runs tbody tr", count: 2)
      end
      expect(TimerRun.pluck(:mode)).to contain_exactly("dashboard", "workspace")
    end

    it "records nothing when a run is cancelled" do
      click_button "Time a task"
      click_button "Start on the static dashboard"
      within(".timer-strip") { click_button "Cancel" }
      within("dialog.timer-panel[open]") { expect(page).to have_css(".timer-status", text: "Nothing was recorded") }
      expect(TimerRun.count).to eq(0)
    end

    it "keeps recorded runs when Morph's learning is reset" do
      click_button "Time a task"
      click_button "Start on the static dashboard"
      answer("Kaveri Bank", "UPI")
      within("dialog.timer-panel[open]") { click_button "Close" }

      the_visitor.forget_feedback!
      expect(TimerRun.count).to eq(1)
    end
  end
end
