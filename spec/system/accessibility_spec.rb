require "rails_helper"

# Automated accessibility checks with axe-core. These find a class of
# machine-detectable problems (names, roles, contrast, structure). They are
# not a substitute for testing with assistive technology, and passing them
# is not a claim of conformance to any standard.
RSpec.describe "Automated accessibility checks (axe-core)", type: :system do
  include_context "with demo data"

  profiles = { "default" => "Default", "low_vision" => "Low vision", "keyboard_only" => "Keyboard only",
               "reduced_motion" => "Reduced motion", "simplified" => "Simplified" }

  def use_theme(theme)
    page.execute_script("document.documentElement.dataset.theme = '#{theme}'")
  end

  profiles.each do |profile, label|
    %w[light dark].each do |theme|
      context "with the #{label} profile and the #{theme} theme" do
        before do
          visit app_path
          wait_for_goal("")
          choose_profile(label) unless profile == "default"
          use_theme(theme)
          wait_for_entrance # check the page at rest, not part-way through its arrival
        end

        it "finds no violations on the dashboard" do
          expect(page).to be_axe_clean
        end

        it "finds no violations in the flagship workspace" do
          choose_goal("investigate_failures")
          expect(page).to be_axe_clean
        end

        it "finds no violations on the home page" do
          page.execute_script("localStorage.setItem('theme', '#{theme}')")
          visit root_path
          expect(page).to have_css("html[data-profile='#{profile}']") unless profile == "default"
          wait_for_entrance
          expect(page).to be_axe_clean
        end

        it "finds no violations with the inspector open" do
          choose_goal("investigate_failures")
          click_button "Why this layout"
          expect(page).to have_css("dialog.inspector[open]")
          expect(page).to have_css("#dashboard-grid[data-state='idle']")
          expect(page).to be_axe_clean
        end
      end
    end
  end

  # The simulated controls' finished state (its colours and its note), in
  # the merchant refund goal, where the controls lead their step.
  %w[light dark].each do |theme|
    it "finds no violations after a simulated control has run, in the #{theme} theme" do
      visit app_path(goal: goal_text(:merchant_refunds))
      wait_for_goal(:merchant_refunds)
      use_theme(theme)
      find("#widget-resolution_actions .control[data-control='review_refunds'] .control-run").click
      expect(page).to have_css("#widget-resolution_actions .control[data-state='done']")
      expect(page).to be_axe_clean
    end
  end
end
