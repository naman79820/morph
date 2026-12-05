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
          visit root_path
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
end
