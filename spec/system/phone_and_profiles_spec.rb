require "rails_helper"

RSpec.describe "The phone flow and accessibility profiles", type: :system do
  include_context "with demo data"

  let(:flagship) { "investigate_failures" }

  def visible_widgets = page.all("article.widget", visible: :visible).map { |w| w["data-widget-id"] }

  describe "on a 390px phone" do
    let(:plan) { plan_for_goal(flagship, viewport: :phone) }

    before do
      emulate_phone
      visit app_path
      wait_for_goal("")
      choose_goal(flagship)
    end

    it "shows one step at a time, because the plan says the flow is stepped" do
      expect(plan.flow).to eq(:stepped)
      expect(page).to have_css("#dashboard-grid[data-flow='stepped']")
      expect(visible_widgets).to eq(plan.steps.first.widget_ids)
      expect(page.all(".step-heading", visible: :visible).size).to eq(1)
      expect(measured_layout).to eq(planned_layout(plan))
      expect(page).to have_css(".pager", text: /Step\s+1 of 4/)
      expect(find(".pager progress").value.to_i).to eq(1)
      expect(page).to have_button("Previous", disabled: true)
    end

    it "moves through the steps with Next and Previous, lead widget first, focus on the step heading" do
      plan.steps.each_cons(2).with_index(2) do |(_, step), number|
        click_button "Next"
        expect(page).to have_css(".pager", text: /Step\s+#{number} of 4/)
        expect(visible_widgets).to eq(step.widget_ids)
        expect(visible_widgets.first).to eq(step.widget_ids.first) # the step's lead comes first
        expect(focused).to eq("step-#{step.key}")
        expect(measured_layout).to eq(planned_layout(plan, step: step.key))
        expect(page.evaluate_script("window.scrollY")).to eq(0)
      end
      expect(page).to have_button("Next", disabled: true)

      click_button "Previous"
      expect(visible_widgets).to eq(plan.steps[2].widget_ids)
    end

    it "jumps straight to a step from the step navigation, and announces it" do
      click_button "Menu" # the step navigation is in the drawer on a phone
      within(".sidebar") { click_button "Resolution" }
      expect(visible_widgets).to eq(plan.step(:action).widget_ids)
      expect(page).to have_css("[role='status'].sr-only", text: "Step 4 of 4: Resolution.", visible: :all)
    end

    it "keeps the bar to one compact row that opens on tap" do
      bar = "document.querySelector('.workspace-bar').getBoundingClientRect().height"
      compact = page.evaluate_script(bar)
      # It used to take about a third of the screen. One row of 44 px touch
      # targets and its padding is about 61 px.
      expect(compact).to be <= 64
      expect(page).to have_no_css("#goal-input", visible: :visible)
      expect(page).to have_css(".bar-toggle[aria-expanded='false']", text: "Investigate today's failed transactions")
      expect(page).to have_button("Next")

      find(".bar-toggle").click
      expect(page).to have_css(".bar-toggle[aria-expanded='true']")
      expect(page).to have_css("#goal-input", visible: :visible)
      expect(page).to have_css("[data-token='task_type']", visible: :visible)
      expect(page.evaluate_script(bar)).to be > compact

      find(".bar-toggle").click
      expect(page).to have_no_css("#goal-input", visible: :visible)
    end

    it "renders the first step on the server after a reload" do
      visit current_url
      wait_for_goal(flagship)
      expect(visible_widgets).to eq(plan.steps.first.widget_ids)
      expect(page).to have_css(".pager", text: /Step\s+1 of 4/)
    end
  end

  it "scrolls through every step on one page on a desktop window" do
    visit app_path
    choose_goal(flagship)
    expect(page).to have_css("#dashboard-grid[data-flow='scroll']")
    expect(page).to have_no_css(".pager", visible: :visible)
    expect(page.all(".step-heading", visible: :visible).size).to eq(4)
  end

  describe "accessibility profiles" do
    before do
      visit app_path
      wait_for_goal("")
      choose_goal(flagship)
    end

    it "starts in the default profile whatever the operating system prefers" do
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-reduced-motion", value: "reduce" },
                                                                                { name: "prefers-contrast", value: "more" } ])
      visit current_url
      wait_for_goal(flagship)
      expect(page).to have_css("html[data-profile='default']")
      expect(find(".profile-menu input[name='profile'][checked]", visible: :all).value).to eq("default")
      expect(measured_layout).to eq(planned_layout(plan_for_goal(flagship)))
    end

    it "applies the system's contrast preference in every profile, without choosing one" do
      muted = "getComputedStyle(document.documentElement).getPropertyValue('--muted').trim()"
      normal = page.evaluate_script(muted)
      page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [ { name: "prefers-contrast", value: "more" } ])
      expect(page.evaluate_script(muted)).not_to eq(normal)
      expect(page).to have_css("html[data-profile='default']")
    end

    it "gives low vision a different layout, larger text and larger targets, and remembers the choice" do
      default = measured_layout
      choose_profile("Low vision")
      plan = plan_for_goal(flagship, profile: :low_vision)

      expect(page).to have_css("#dashboard-grid[data-flow='stepped'][data-density='spacious']")
      expect(measured_layout).to eq(planned_layout(plan))
      expect(measured_layout).not_to eq(default)
      expect(page.evaluate_script("getComputedStyle(document.documentElement).fontSize")).to eq("20px")
      expect(page.evaluate_script("document.querySelector('.widget-dismiss').getBoundingClientRect().height")).to be >= 44
      expect(the_visitor.profile).to eq("low_vision")

      visit current_url
      wait_for_goal(flagship)
      expect(page).to have_css("html[data-profile='low_vision']")
      expect(measured_layout).to eq(planned_layout(plan))
    end

    it "gives simplified the answer first, in three steps" do
      choose_profile("Simplified")
      plan = plan_for_goal(flagship, profile: :simplified)
      expect(page.all(".stepper .step-title").map(&:text)).to eq([ "Root cause", "Failed transactions", "Resolution" ])
      expect(measured_layout).to eq(planned_layout(plan))
      expect(page).to have_css("html[data-motion='none']")
    end

    it "keeps the default layout in the reduced-motion profile and only removes the motion" do
      default = measured_layout
      choose_profile("Reduced motion")
      expect(measured_layout).to eq(default)
      expect(page).to have_css("html[data-motion='none']")
      expect(page).to have_css("#dashboard-grid[data-flow='scroll']")
    end

    it "keeps the default layout in the keyboard-only profile, with larger targets and a stronger focus ring" do
      default = measured_layout
      choose_profile("Keyboard only")
      expect(measured_layout).to eq(default)
      expect(page.evaluate_script("document.querySelector('.widget-pin').getBoundingClientRect().height")).to be >= 32
      expect(page.evaluate_script("getComputedStyle(document.documentElement).getPropertyValue('--focus-w').trim()")).to eq("3px")
      expect(page).to have_css("#widget-failed_transactions .widget-pin", visible: :visible)
      expect(page).to have_css("#widget-failed_transactions .widget-dismiss", visible: :visible)
    end

    it "puts widgets in the document in the plan's step order, so focus order follows it" do
      choose_profile("Keyboard only")
      plan = plan_for_goal(flagship, profile: :keyboard_only)
      expect(visible_widgets).to eq(plan.placements.map(&:widget_id))
    end
  end

  it "announces every morph to screen readers with a short summary" do
    visit app_path
    wait_for_goal("")
    choose_goal(flagship)
    expect(page).to have_css("[role='status'].sr-only", text: "Layout changed. 4 steps, 10 widgets. Step 1: Failed transactions.", visible: :all)
    expect(focused).to eq("step-symptom")

    click_link "Dashboard"
    wait_for_goal("")
    expect(page).to have_css("[role='status'].sr-only", text: "Layout changed. The dashboard: 8 widgets, 12 in the widget library.", visible: :all)
    expect(focused).to eq("goal-input")
  end
end
