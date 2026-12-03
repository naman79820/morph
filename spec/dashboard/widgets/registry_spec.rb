require "rails_helper"

RSpec.describe Widgets::Registry do
  let(:registry) { Widgets.registry }
  let(:view_dir) { Rails.root.join("app/views/widgets") }

  def declaration(id)
    Widgets::Declaration.new(id: id, title: id.humanize, stage: :cause, serves: { investigate: 1.0 }, reads: %i[transactions],
                             sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] })
  end

  it "discovers the 20 widget classes in dashboard order" do
    expect(registry.ids).to eq(Widgets::ORDER)
    expect(registry.size).to eq(20)
  end

  it "is valid at boot, with a view for every widget" do
    expect(registry.problems(view_dir: view_dir)).to be_empty
  end

  it "gives every widget a purpose that starts a plain sentence" do
    expect(registry.declarations.map(&:purpose)).to all(match(/\A(Shows|Lists|Ranks|Suggests) /))
  end

  it "rejects duplicate ids" do
    broken = described_class.new([ declaration("twin"), declaration("twin") ])
    expect { broken.validate! }.to raise_error(Widgets::Registry::Invalid, /"twin" is declared 2 times/)
  end

  it "rejects a widget with no view" do
    expect(registry.with(declaration("ghost")).problems(view_dir: view_dir))
      .to eq([ 'widget "ghost" has no view at app/views/widgets/_ghost.html.erb' ])
  end

  it "rejects entries that are not declarations" do
    expect(described_class.new([ "kpi_gmv" ]).problems).to include(a_string_matching(/is not a Widgets::Declaration/))
  end

  it "rejects an ORDER entry that has no class file" do
    expect { described_class.discover(order: Widgets::ORDER + [ "missing_widget" ]) }
      .to raise_error(Widgets::Registry::Invalid, /no class file: missing_widget/)
  end

  it "appends widgets that are not in the curated order, alphabetically" do
    partial = described_class.discover(order: Widgets::ORDER - %w[top_merchants alerts])
    expect(partial.ids.last(2)).to eq(%w[alerts top_merchants])
  end

  it "rejects invalid sizes, stages and default sizes when a declaration is built" do
    base = { id: "x", title: "X", serves: { investigate: 1.0 }, reads: [], stage: :cause,
             sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] } }
    expect { Widgets::Declaration.new(**base, sizes: { compact: [ 3, 1 ] }) }.to raise_error(ArgumentError, /needs all sizes/)
    expect { Widgets::Declaration.new(**base, sizes: base[:sizes].merge(expanded: [ 13, 3 ])) }.to raise_error(ArgumentError, /bad span/)
    expect { Widgets::Declaration.new(**base, stage: :finale) }.to raise_error(ArgumentError, /unknown stage/)
    expect { Widgets::Declaration.new(**base, default_size: :huge) }.to raise_error(ArgumentError, /unknown default size/)
  end
end
