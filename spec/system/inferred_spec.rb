require "rails_helper"

RSpec.describe "Inferred intent in the browser", type: :system do
  include_context "with demo data"

  let(:alert_goal) { "Alert: Kaveri Bank UPI success rate below 85%" }
  let(:inferred_intent) { AlertIntent.from_alert(Alert.critical.find_by!(metric: "upi_success_rate")) }

  before do
    visit root_path
    wait_for_goal("")
  end

  describe "the simulated alert" do
    it "announces itself at once, then morphs to the inferred investigation when the user pauses" do
      click_button "Simulate alert"
      expect(page).to have_css(".notice-alert", text: "Kaveri Bank UPI success rate below 85%. The layout will switch to an investigation when you pause.")
      expect(page).to have_css(".notice-alert .pill", text: /simulated alert/i)
      expect(page).to have_css("#dashboard-grid[data-mode='dashboard']") # nothing has moved yet

      wait_for_goal(alert_goal)
      plan = plan_for_goal("x", intent: inferred_intent)
      expect(measured_layout).to eq(planned_layout(plan))
      expect(page).to have_css(".tier-badge[data-tier='inferred_alert']", text: "Understood by: Inferred from an alert · 90% sure")
      expect(find("[data-token='banks']").value).to eq("kaveri")
      expect(page).to have_css(".notice-alert", text: "The layout changed to investigate it.")
      expect(focused("textContent")).to eq("Undo")
    end

    it "waits while the user is typing, however long that takes" do
      click_button "Simulate alert"
      input = find("#goal-input")
      9.times do
        input.send_keys("a")
        sleep 0.5
      end
      # 4.5 seconds have passed, longer than the pause the morph waits for.
      expect(page).to have_css("#dashboard-grid[data-mode='dashboard'][data-goal='']")
      expect(page).to have_css("article.widget", count: 8, visible: :visible)

      wait_for_goal(alert_goal) # once the typing stops
    end

    it "can be switched to at once, or declined" do
      click_button "Simulate alert"
      click_button "Switch now"
      wait_for_goal(alert_goal)

      click_link "Dashboard"
      wait_for_goal("")
      click_button "Simulate alert"
      click_button "Not now"
      expect(page).to have_no_css(".notice-alert", visible: :visible)
      sleep 3.5
      expect(page).to have_css("#dashboard-grid[data-mode='dashboard']")
    end

    it "undoes back to the dashboard it interrupted" do
      click_button "Simulate alert"
      click_button "Switch now"
      wait_for_goal(alert_goal)

      click_button "Undo"
      wait_for_goal("")
      expect(page).to have_css("article.widget", count: 8, visible: :visible)
      expect(page.all("article.widget").map { |w| w["data-widget-id"] }).to eq(overview_plan.placements.map(&:widget_id))
      expect(page).to have_no_css(".notice-alert", visible: :visible)
    end

    it "undoes back to the goal it interrupted, exactly as it was" do
      choose_goal("settlement_report")
      before_alert = measured_layout
      click_button "Simulate alert"
      click_button "Switch now"
      wait_for_goal(alert_goal)
      expect(measured_layout).not_to eq(before_alert)

      click_button "Undo"
      wait_for_goal("settlement_report")
      expect(measured_layout).to eq(before_alert)
      expect(page).to have_css(".tier-badge[data-tier='rules']")
      expect(find("#goal-input").value).to eq(goal_text("settlement_report"))
    end

    [ "Simplified", "Reduced motion" ].each do |profile|
      it "asks first, and changes nothing by itself, in the #{profile} profile" do
        choose_profile(profile)
        click_button "Simulate alert"
        expect(page).to have_css(".notice-alert", text: "Switch to an investigation layout?")
        sleep 4
        expect(page).to have_css("#dashboard-grid[data-mode='dashboard']")

        click_button "Switch now"
        wait_for_goal(alert_goal)
      end
    end
  end

  describe "the suggestion from recent activity" do
    it "appears only after three widgets for another task drew interest, and only offers" do
      choose_goal("settlement_report")

      find(".dock-chip[data-widget-id='failed_transactions']").click
      expect(page).to have_css("#widget-failed_transactions", visible: :visible)
      wait_for_goal("settlement_report")
      find(".dock-chip[data-widget-id='failure_reasons']").click
      expect(page).to have_css("#widget-failure_reasons", visible: :visible)
      wait_for_goal("settlement_report")
      expect(page).to have_no_css(".notice[role='status']", visible: :visible)

      find(".dock-chip[data-widget-id='bank_hour_heatmap']").click
      expect(page).to have_css(".notice[role='status']", text: "It looks like you are investigating a problem. Switch to a layout for that?")
      expect(find("[data-token='task_type']").value).to eq("report") # it has not switched by itself

      click_button "Switch"
      expect(page).to have_css(".tier-badge[data-tier='inferred_activity']", text: "Inferred from your recent activity")
      expect(find("[data-token='task_type']").value).to eq("investigate")
      expect(page.first(".step-heading .step-title").text).to eq("Failed transactions")
    end

    it "is not offered again once declined" do
      choose_goal("settlement_report")
      %w[failed_transactions failure_reasons bank_hour_heatmap].each do |id|
        find(".dock-chip[data-widget-id='#{id}']").click
        expect(page).to have_css("#widget-#{id}", visible: :visible)
        expect(page).to have_css("#dashboard-grid[data-state='idle']")
      end
      click_button "No thanks"
      expect(page).to have_no_css(".notice[role='status']", visible: :visible)

      find(".dock-chip[data-widget-id='kpi_failed']").click
      expect(page).to have_css("#widget-kpi_failed", visible: :visible)
      expect(page).to have_css("#dashboard-grid[data-state='idle']")
      expect(page).to have_no_css(".notice[role='status']", visible: :visible)
    end
  end
end
