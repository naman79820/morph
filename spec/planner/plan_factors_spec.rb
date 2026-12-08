require "rails_helper"

# Screen space and device are separate signals, and every plan names the
# brief's factors that shaped it and what each one changed.
RSpec.describe PlanFactors do
  let(:engine) { IntentEngine.new(llm: nil) }
  let(:investigate) { engine.resolve("Investigate today's failed transactions").intent }
  let(:urgent) { engine.resolve("Urgent: why are Kaveri Bank UPI payments failing?").intent }

  def plan(intent: investigate, viewport: :desktop, **inputs)
    LayoutPlanner.plan(intent: intent, registry: Widgets.registry, viewport: viewport, **inputs)
  end

  def effect(plan, key) = plan.factor(key).effect

  describe "screen space and device, apart" do
    it "gives a phone one step at a time and a narrow desktop window every step in one scroll" do
      phone = plan(viewport: :phone, device: :touch)
      narrow = plan(viewport: :phone, device: :pointer)
      expect([ phone.columns, narrow.columns ]).to eq([ 1, 1 ])
      expect([ phone.flow, narrow.flow ]).to eq(%i[stepped scroll])
      expect([ phone.summary, narrow.summary ]).to all(include("Screen: Narrow"))
    end

    it "says which of the two caused the change" do
      expect(effect(plan(viewport: :phone, device: :touch), :device)).to start_with("One step at a time")
      expect(effect(plan(viewport: :phone, device: :pointer), :device)).to include("a narrow window used with a mouse is not a phone")
      expect(plan(viewport: :phone, device: :pointer).factor(:screen).value).to eq("Narrow, 1 column")
    end

    it "takes a phone-sized screen as a phone when the browser does not say" do
      expect(plan(viewport: :phone).device).to eq(:touch)
      expect(plan(viewport: :desktop).device).to eq(:pointer)
    end

    it "steps low vision on every screen, and says the profile did it" do
      low_vision = plan(device: :pointer, profile: :low_vision)
      expect(low_vision.flow).to eq(:stepped)
      expect(effect(low_vision, :device)).to eq("One step at a time, because of the Low vision profile")
    end
  end

  describe "the factors" do
    it "names task, urgency, screen, device, history, profile and density in one line" do
      expect(plan(intent: urgent).summary)
        .to eq("Task: Investigate · Urgency: High · Screen: Wide · Device: Mouse · History: None yet · Profile: Default · Density: Compact")
    end

    it "gives the task's step order, answer first for the simplified profile" do
      expect(effect(plan, :task)).to eq("Steps in the task's order: Failed transactions → Root cause → Related events → Resolution")
      expect(effect(plan(profile: :simplified), :task)).to start_with("Steps in the task's order: Root cause →").and end_with("Answer first: the cause comes before the symptom")
    end

    it "says what urgency raised" do
      expect(effect(plan(intent: urgent), :urgency)).to start_with("Raised 9 widgets that matter most when it is urgent: Failed transactions")
      expect(effect(plan, :urgency)).to eq("No widget raised: the goal is not urgent")
    end

    it "states density: comfortable on the overview, compact for a goal, spacious for low vision" do
      overview = plan(intent: nil)
      expect([ overview.density, plan.density, plan(profile: :low_vision).density ]).to eq(%i[comfortable compact spacious])
      expect(overview.summary).to end_with("Density: Comfortable")
      expect(effect(plan, :density)).to eq("Tighter than the overview (comfortable), so the whole task fits")
    end

    it "counts the visitor's history and names the widgets it moved" do
      pinned = plan(pinned: { investigate: %w[settlement_summary] })
      expect(pinned.factor(:history).short).to eq("1 pin")
      expect(effect(pinned, :history)).to eq("Your feedback moved #{Widgets.registry.fetch('settlement_summary').title}: each card says why")
      expect(pinned.placement("settlement_summary").feedback_note).to start_with("Brought in because you pinned it")
    end

    it "tells a visitor with no history how to make some" do
      expect(effect(plan, :history)).to include("Pin or hide a widget and this plan changes")
    end
  end
end
