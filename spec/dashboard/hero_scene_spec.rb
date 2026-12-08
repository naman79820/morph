require "rails_helper"

# The hero's miniature must be the planner's own layouts, not a drawing.
RSpec.describe HeroScene do
  subject(:scene) { described_class.build }

  let(:plans) do
    [ nil, *described_class::GOALS.map { |name| SampleIntents.fetch(name) } ].map do |intent|
      LayoutPlanner.plan(intent: intent, registry: Widgets.registry, viewport: :desktop)
    end
  end

  it "has one card for every widget, in dashboard order, sized as on the dashboard" do
    expect(scene.cells.map(&:id)).to eq(Widgets::ORDER)
    scene.cells.each do |cell|
      expect([ cell.width, cell.height ]).to eq(Widgets.registry.fetch(cell.id).dashboard_span), cell.id
      home = plans.first.placement(cell.id)
      expect([ home.col_span, home.row_span ]).to eq([ cell.width, cell.height ]), cell.id if home
    end
  end

  it "puts every placed card in the planner's column, at the planner's width, in every layout" do
    plans.each_with_index do |plan, layout|
      plan.placements.each do |placement|
        cell = scene.cells.find { |candidate| candidate.id == placement.widget_id }
        x, _y, x_scale, = cell.frames[layout]
        expect(x).to eq(placement.col - 1), "#{placement.widget_id} in layout #{layout}"
        expect(x_scale).to be_within(0.001).of(placement.col_span.fdiv(cell.width))
      end
    end
  end

  it "keeps the planner's order down the page" do
    plans.each_with_index do |plan, layout|
      tops = plan.placements.map { |placement| scene.cells.find { |cell| cell.id == placement.widget_id }.frames[layout][1] }
      rows = plan.placements.map(&:row)
      expect(tops.each_cons(2).zip(rows.each_cons(2)).all? { |(a, b), (row_a, row_b)| (a <=> b) == (row_a <=> row_b) }).to be(true), "layout #{layout}"
    end
  end

  it "sends parked widgets to the dock row, small and dimmed" do
    plans.each_with_index do |plan, layout|
      plan.parked.each do |entry|
        cell = scene.cells.find { |candidate| candidate.id == entry.widget_id }
        _x, y, x_scale, _y_scale, opacity = cell.frames[layout]
        expect(y).to eq(described_class::DOCK_TOP)
        expect(x_scale).to be < 0.5
        expect(opacity).to be < 1
      end
    end
  end

  it "names each layout by its goal, in the suggested goals' own words" do
    expect(scene.captions).to eq([ "The dashboard", "Investigate today's failed transactions",
                                   "Urgent: why are Kaveri Bank UPI payments failing?",
                                   "Sort out refunds for Urban Threads", "Prepare yesterday's settlement report" ])
  end

  describe "the before-and-after miniature" do
    it "is the dashboard and the flagship workspace, as in the hero" do
      pair = described_class.build(:before_after)
      expect(pair.captions).to eq(scene.captions.first(2))
      expect(pair.cells.map { |cell| cell.frames.size }.uniq).to eq([ 2 ])
      expect(pair.cells.map { |cell| cell.frames.first(2) }).to eq(scene.cells.map { |cell| cell.frames.first(2) })
    end
  end

  describe "the profiles miniature" do
    let(:profiles) { described_class.build(:profiles) }
    let(:plan_for) do
      ->(profile) { LayoutPlanner.plan(intent: SampleIntents.fetch("investigate_failures"), registry: Widgets.registry, viewport: :desktop, profile: profile) }
    end

    it "has one layout per profile, named as in the profile menu, and travels only where the plan moves" do
      expect(profiles.captions).to eq(LayoutPlanner::PROFILES.map { |profile| described_class::PROFILE_NAMES.fetch(profile) })
      expect(profiles.moves).to eq(LayoutPlanner::PROFILES.map { |profile| plan_for.call(profile).motion == :move })
    end

    it "draws a one-step-at-a-time layout as the screen first shows it: the first step's widgets, the rest out of sight" do
      %i[low_vision simplified].each do |profile|
        plan = plan_for.call(profile)
        layout = LayoutPlanner::PROFILES.index(profile)
        first, later = plan.placements.partition { |placement| placement.step == plan.steps.first.key }
        shown = ->(placement) { profiles.cells.find { |cell| cell.id == placement.widget_id }.frames[layout].last }
        expect(first.map(&shown)).to all(eq(1)), profile.to_s
        expect(later.map(&shown)).to all(eq(0)), profile.to_s
      end
    end

    it "gives the profiles that keep the default plan the default layout" do
      default, keyboard, reduced = %i[default keyboard_only reduced_motion].map { |profile| LayoutPlanner::PROFILES.index(profile) }
      expect(profiles.cells.map { |cell| [ cell.frames[keyboard], cell.frames[reduced] ] }).to eq(profiles.cells.map { |cell| [ cell.frames[default] ] * 2 })
    end
  end

  it "shows a step heading only in layouts that have that step" do
    step_counts = plans.map { |plan| plan.steps.count(&:row) }
    scene.headings.each_with_index do |frames, step|
      frames.each_with_index do |(_top, shown), layout|
        expect(shown).to eq(0) if step >= step_counts[layout]
      end
    end
    expect(scene.headings.size).to eq(step_counts.max)
  end
end
