require "rails_helper"

RSpec.describe "The command bar", type: :system do
  include_context "with demo data"

  before do
    visit app_path
    wait_for_goal("")
  end

  it "morphs to the flagship plan when the flagship goal is typed" do
    type_goal("Investigate today's failed transactions")
    wait_for_goal("Investigate today's failed transactions")

    expect(measured_layout).to eq(planned_layout(plan_for_goal("investigate_failures")))
    expect(page.all(".step-heading .step-title").map(&:text)).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
  end

  it "understands a goal in the user's own words, typos included" do
    type_goal("why is kaveri upi faling")
    wait_for_goal("why is kaveri upi faling")

    expect(find("[data-token='task_type']").value).to eq("investigate")
    expect(find("[data-token='banks']").value).to eq("kaveri")
    expect(find("[data-token='payment_methods']").value).to eq("upi")
    expect(page).to have_css(".tier-badge[data-tier='rules']", text: "Understood by: Rules · 70% sure")
  end

  it "works for every suggested goal with no language-model key set" do
    expect(ENV.fetch("GROQ_API_KEY", nil)).to be_nil
    SampleIntents::ALL.each_key do |name|
      choose_goal(name)
      expect(measured_layout).to eq(planned_layout(plan_for_goal(name)))
      expect(page).to have_css(".tier-badge[data-tier='rules']")
      click_link "Dashboard"
      wait_for_goal("")
    end
  end

  it "opens from Ctrl+K anywhere on the page" do
    find("#widget-alerts").click
    find("body").send_keys([ :control, "k" ])
    expect(page.evaluate_script("document.activeElement.id")).to eq("goal-input")
  end

  it "re-plans when a token is edited, and says the user edited it" do
    type_goal("Why are Kaveri Bank UPI payments failing?")
    wait_for_goal("Why are Kaveri Bank UPI payments failing?")
    original = measured_layout

    find("[data-token='task_type']").select("Report")
    expect(page).to have_css(".tier-badge[data-tier='edited']", text: "Understood by: Edited by you")
    wait_for_goal("Why are Kaveri Bank UPI payments failing?")

    edited = understood("Why are Kaveri Bank UPI payments failing?").intent.with(task_type: :report)
    expect(measured_layout).not_to eq(original)
    expect(measured_layout).to eq(planned_layout(plan_for_goal("x", intent: edited)))
    expect(page.first(".step-heading .step-title").text).to eq("Settlement batch")
  end

  it "re-plans widget data when the bank token is changed" do
    type_goal("Why are Kaveri Bank UPI payments failing?")
    wait_for_goal("Why are Kaveri Bank UPI payments failing?")

    find("[data-token='banks']").select("Northbridge Bank")
    expect(page).to have_css(".tier-badge[data-tier='edited']")
    expect(page).to have_css("#dashboard-grid[data-state='idle']")
    banks = all("#widget-failed_transactions tbody tr td:nth-child(4)").map(&:text).uniq
    expect(banks).to eq([ "Northbridge" ])
  end

  it "says so, and still shows a layout, when it is only a best guess" do
    type_goal("what's going on with UPI")
    wait_for_goal("what's going on with UPI")

    expect(page).to have_css(".tier-badge[data-tier='rules_low_confidence']", text: "Rules, low confidence")
    expect(page).to have_css(".engine-message", text: "I was not sure what you meant")
  end

  it "stays on the dashboard with a helpful message when nothing is understood" do
    type_goal("asdf qwerty")

    expect(page).to have_css(".engine-message", text: "I could not tell what you want to do")
    expect(page).to have_css("#dashboard-grid[data-mode='dashboard'][data-state='idle']")
    expect(page).to have_css("article.widget", count: 8, visible: :visible)
    expect(page).to have_current_path("/app")
  end

  it "names a bank it does not know instead of guessing" do
    type_goal("investigate Atlantis Bank failures")
    wait_for_goal("investigate Atlantis Bank failures")
    expect(page).to have_css(".engine-message", text: "I do not know “Atlantis Bank”, so I left it out.")
    expect(find("[data-token='banks']").value).to eq("")
  end

  it "recalls recent goals from the suggestion list with the arrow keys" do
    type_goal("settlement report for yesterday")
    wait_for_goal("settlement report for yesterday")
    type_goal("compare Kaveri and Lotus")
    wait_for_goal("compare Kaveri and Lotus")

    input = find("#goal-input")
    input.set("") # an empty field lists recent goals first
    recent = page.all("#goal-suggestions [role='option'][data-kind='goal']").map { |option| option.text.squish }
    expect(recent.first(2)).to eq([ "compare Kaveri and Lotus Recent", "settlement report for yesterday Recent" ])

    expect(page).to have_css("#goal-suggestions [role='option']", minimum: 2)
    input.send_keys(:down, :down, :enter) # the second one
    wait_for_goal("settlement report for yesterday")
  end

  it "keeps a typed goal on reload" do
    type_goal("why is kaveri upi faling")
    wait_for_goal("why is kaveri upi faling")
    visit current_url

    wait_for_goal("why is kaveri upi faling")
    expect(find("#goal-input").value).to eq("why is kaveri upi faling")
    expect(find("[data-token='banks']").value).to eq("kaveri")
  end
end
