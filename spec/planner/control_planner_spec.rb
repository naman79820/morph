require "rails_helper"

# The control planner is pure: none of these examples touch the database.
RSpec.describe ControlPlanner do
  let(:labels) { { banks: { "kaveri" => "Kaveri Bank", "northbridge" => "Northbridge Bank" }, merchants: { "urban-threads" => "Urban Threads" } } }

  def keys_for(name) = described_class.plan(SampleIntents.fetch(name), entity_labels: labels).map(&:key)

  it "offers each sample goal the controls its task and entities call for, best first" do
    expect(keys_for("investigate_failures")).to eq(%i[notify_bank review_timeouts track_reversals])
    expect(keys_for("settlement_report")).to eq(%i[export_report release_settlements])
    expect(keys_for("merchant_refunds")).to eq(%i[review_refunds notify_bank reroute_upi release_settlements])
    expect(keys_for("compare_banks")).to eq(%i[watch_metric export_report])
  end

  it "pages the on-call engineer only when the goal is urgent" do
    expect(keys_for("investigate_kaveri")).to eq(%i[notify_bank page_oncall review_timeouts track_reversals])
    expect(keys_for("investigate_failures")).not_to include(:page_oncall)
  end

  it "says why, naming what the goal named" do
    control = described_class.plan(SampleIntents.fetch("merchant_refunds"), entity_labels: labels).first
    expect(control.reason).to eq("Useful when resolving; aimed at Urban Threads, named in your goal")
    expect(control.score).to eq(1.1)
  end

  it "offers the dashboard the controls the open alerts call for" do
    controls = described_class.plan(nil)
    expect(controls.map(&:key)).to eq(described_class::DASHBOARD.first(described_class::SHOWN))
    expect(controls.map(&:reason).uniq).to eq([ "The open alerts call for this" ])
  end

  it "is part of the layout plan, so the browser gets it with every morph" do
    plan = LayoutPlanner.plan(intent: SampleIntents.fetch("settlement_report"), registry: Widgets.registry, viewport: :desktop)
    expect(plan.as_json["controls"].pluck("key")).to eq(%w[export_report release_settlements])
  end

  it "has no database, clock or randomness in its source" do
    source = Rails.root.join("app/planner/control_planner.rb").read
    expect(source).not_to match(/\b(Time|Date|Random|rand|ActiveRecord|\.where|\.find_by|Demo)\b/)
  end
end
