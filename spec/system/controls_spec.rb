require "rails_helper"

RSpec.describe "Simulated controls, chosen by the goal", type: :system do
  include_context "with demo data"

  def offered = all("#widget-resolution_actions .control:not([hidden])").map { |row| row["data-control"] }

  def wait_for_offered(keys)
    expect(page).to have_css("#widget-resolution_actions .control:not([hidden])", count: keys.size)
    expect(offered).to eq(keys.map(&:to_s))
  end

  it "offers the controls the plan chose, in its order, aimed at what the goal names" do
    visit app_path(goal: goal_text(:merchant_refunds))
    wait_for_goal(:merchant_refunds)
    wait_for_offered(%i[review_refunds notify_bank reroute_upi release_settlements])
    within("#widget-resolution_actions .control[data-control='review_refunds']") do
      expect(page).to have_text("Review Urban Threads refunds")
      expect(page).to have_text("Useful when resolving; aimed at Urban Threads, named in your goal")
    end
  end

  it "follows a change of task that does not reload the widget" do
    visit app_path(goal: goal_text(:investigate_failures))
    wait_for_goal(:investigate_failures)
    wait_for_offered(%i[notify_bank review_timeouts track_reversals])
    loads = page.evaluate_script("performance.getEntriesByType('resource').filter((r) => r.name.includes('/widgets/resolution_actions')).length")
    find("[data-token='task_type']").select("Resolve")
    wait_for_offered(%i[notify_bank reroute_upi review_refunds track_reversals])
    expect(page.evaluate_script("performance.getEntriesByType('resource').filter((r) => r.name.includes('/widgets/resolution_actions')).length")).to eq(loads)
  end

  it "runs a control as a simulation, says so, and changes no data" do
    visit app_path(goal: goal_text(:merchant_refunds))
    wait_for_goal(:merchant_refunds)
    counts = [ Refund.count, Refund.unresolved.count, Alert.count, Settlement.held.count ]
    row = find("#widget-resolution_actions .control[data-control='review_refunds']")
    width = row.find(".control-run").evaluate_script("this.getBoundingClientRect().width")
    row.find(".control-run").click
    expect(row).to have_css(".control-run", text: "Running")
    expect(row).to have_css(".control-run", text: "Done")
    expect(row).to have_text("Simulated: nothing was sent and no data changed.")
    expect(page).to have_css("[data-controls-target='status']", text: "Review Urban Threads refunds: simulated.", visible: :all)
    expect(row.find(".control-run").evaluate_script("this.getBoundingClientRect().width")).to eq(width)
    expect([ Refund.count, Refund.unresolved.count, Alert.count, Settlement.held.count ]).to eq(counts)
  end

  it "keeps still in the reduced-motion profile" do
    visit app_path(goal: goal_text(:merchant_refunds))
    wait_for_goal(:merchant_refunds)
    choose_profile("Reduced motion")
    row = find("#widget-resolution_actions .control[data-control='review_refunds']")
    row.find(".control-run").click
    expect(row).to have_css(".control-run", text: "Running")
    expect(page.evaluate_script("document.getAnimations().filter((a) => (a.animationName || '').startsWith('control-')).length")).to eq(0)
    expect(row).to have_css(".control-run", text: "Done")
    expect(page.evaluate_script("document.getAnimations().filter((a) => (a.animationName || '').startsWith('control-')).length")).to eq(0)
  end
end
