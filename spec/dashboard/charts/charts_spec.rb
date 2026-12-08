require "rails_helper"

RSpec.describe "Charts" do
  describe Charts::Sparkline do
    it "draws one smooth line across the full width, bridging a gap rather than dropping to zero" do
      chart = described_class.new(values: [ 1, 2, nil, 4 ], label: "x")
      expect(chart.points.map(&:first)).to eq([ 0.0, 33.33, 100.0 ])
      expect(chart.path).to start_with("M0.0 36.0")
      expect(chart.path.scan("M").size).to eq(1)
      expect(chart.path).to include("C")
    end

    it "ends at the latest value, inside the box" do
      chart = described_class.new(values: [ 1, 4, nil ], label: "x")
      expect(chart.end_point).to eq([ 50.0, 4.0 ])
    end

    it "draws nothing for fewer than two points" do
      expect(described_class.new(values: [ 5, nil ], label: "x").path).to eq("")
    end
  end

  describe Charts::Line do
    subject(:chart) do
      described_class.new(label: "x", x_labels: {}, series: [ { name: "a", values: [ 0, 35, nil, 10 ], tone: :accent } ])
    end

    it "fits the y axis to the data in a few even, readable steps" do
      expect(chart.y_max).to eq(40)
      expect(chart.y_ticks).to eq([ [ 0.0, "40" ], [ 25.0, "30" ], [ 50.0, "20" ], [ 75.0, "10" ], [ 100.0, "0" ] ])
    end

    it "keeps the axis close to the peak at any magnitude" do
      tops = [ 74, 33.3, 9, 0.4, 1180 ].to_h do |peak|
        [ peak, described_class.new(label: "x", x_labels: {}, series: [ { name: "a", values: [ peak ], tone: :accent } ]).y_max ]
      end
      expect(tops).to eq(74 => 80, 33.3 => 40, 9 => 10, 0.4 => 0.4, 1180 => 1500)
    end

    it "maps values to the plot box with 0 at the bottom" do
      expect(chart.path(chart.series.first)).to start_with("M0.0 100.0")
    end

    it "rejects tones outside the palette" do
      expect { described_class.new(label: "x", x_labels: {}, series: [ { name: "a", values: [ 1 ], tone: :pink } ]) }
        .to raise_error(ArgumentError)
    end
  end

  describe Charts::Bars do
    it "scales horizontal bars to the largest item" do
      chart = described_class.new(label: "x", items: [ { label: "a", value: 50 }, { label: "b", value: 25 } ])
      expect(chart.percent(25)).to eq(50.0)
    end

    it "stacks vertical segments bottom-up and skips zeros" do
      chart = described_class.new(label: "x", max: 10,
                                  columns: [ { label: "t", segments: [ { value: 5, tone: :faint }, { value: 0, tone: :warn }, { value: 5, tone: :danger } ] } ])
      rects = chart.stack(0)
      expect(rects.size).to eq(2)
      expect(rects.map { |r| r[:y] }).to eq([ "50.0", "0.0" ])
    end
  end

  describe Charts::Heatmap do
    subject(:chart) do
      described_class.new(label: "x", column_labels: {},
                          rows: [ { label: "r", cells: [ { value: 0, title: "" }, { value: 50, title: "" }, { value: nil, title: "" } ] } ])
    end

    it "puts each value in a fixed band and leaves missing data blank" do
      expect([ 0, 0.9, 1, 4.9, 5, 12, 20, 29.9, 30, 50 ].map { |v| chart.level(v) }).to eq([ 0, 0, 1, 1, 2, 3, 4, 4, 5, 5 ])
      expect(chart.level(nil)).to be_nil
    end

    it "prints the value on the worst cells only" do
      expect([ 19, 20, 35, nil ].map { |v| chart.labelled?(v) }).to eq([ false, true, true, false ])
    end

    it "spells out every band in the legend" do
      expect(chart.legend.map(&:last)).to eq([ "under 1", "1–5", "5–10", "10–20", "20–30", "30+" ])
    end
  end

  it "renders every chart as SVG" do
    view = ApplicationController.new.view_context
    html = view.render(Charts::Sparkline.new(values: [ 1, 2 ], label: "spark"))
    expect(html).to include("<svg", 'aria-label="spark"')
  end
end
