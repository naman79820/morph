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
                                   "Prepare yesterday's settlement report", "Sort out refunds for Urban Threads" ])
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
