require "rails_helper"

RSpec.describe Widgets do
  describe "declarations" do
    it "registers exactly 20 widgets with unique ids matching their order" do
      ids = described_class.classes.map { |k| k.declaration.id }
      expect(ids.size).to eq(20)
      expect(ids).to eq(described_class::ORDER)
    end

    it "gives every widget all three size variants within the 12-column grid" do
      described_class.classes.each do |klass|
        sizes = klass.declaration.sizes
        expect(sizes.keys).to match_array(described_class::SIZE_NAMES), klass.name
        expect(sizes[:compact][1]).to eq(1), "#{klass.name} compact should be one row"
        expect(sizes[:expanded][0]).to be >= sizes[:standard][0], "#{klass.name} expanded is narrower than standard"
      end
    end

    it "declares task affinities, a stage and the tables each widget reads" do
      described_class.classes.each do |klass|
        declaration = klass.declaration
        expect(declaration.serves).not_to be_empty
        expect(described_class::STAGES).to include(declaration.stage)
        expect(declaration.reads).not_to be_empty
      end
    end

    it "rejects an invalid declaration" do
      expect {
        Widgets::Declaration.new(id: "x", title: "X", serves: { dance: 1.0 }, stage: :overview, reads: [],
                                 sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] })
      }.to raise_error(ArgumentError, /unknown task types/)
    end
  end

  describe "loading" do
    include_context "with demo data"

    let(:context) { DashboardContext.new }

    it "loads every widget's data from the seeded database" do
      described_class.build(context).each do |widget|
        expect(widget.locals).to be_a(Hash), widget.id
      end
    end

    it "finds the incident from the data on the static dashboard" do
      heatmap = Widgets::BankHourHeatmap.new(context).locals
      expect(heatmap[:worst_bank].code).to eq("kaveri")
      expect(heatmap[:worst_cell][:hour]).to be_between(11, 12)

      reasons = Widgets::FailureReasons.new(context).locals
      expect(reasons[:rows].first[:code]).to eq("UPI_BANK_TIMEOUT")
    end

    it "narrows payment widgets with entity filters" do
      kaveri = DashboardContext.new(entities: { banks: [ "kaveri" ] })
      rows = Widgets::FailedTransactions.new(kaveri).locals[:rows]
      expect(rows.map { |t| t.bank.code }.uniq).to eq([ "kaveri" ])
    end
  end
end
