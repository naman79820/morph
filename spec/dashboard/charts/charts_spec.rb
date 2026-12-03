require "rails_helper"

RSpec.describe "Charts" do
  describe Charts::Sparkline do
    it "draws a path across the full width and breaks it at gaps" do
      path = described_class.new(values: [ 1, 2, nil, 4 ], label: "x").path
      expect(path).to start_with("M0.0 ")
      expect(path.scan("M").size).to eq(2)
      expect(path).to include("100.0 ")
    end

    it "draws nothing for fewer than two points" do
      expect(described_class.new(values: [ 5 ], label: "x").path).to eq("")
    end
  end

  describe Charts::Line do
    subject(:chart) do
      described_class.new(label: "x", x_labels: {}, series: [ { name: "a", values: [ 0, 35, nil, 10 ], tone: :accent } ])
    end

    it "rounds the y axis up to a readable maximum" do
      expect(chart.y_max).to eq(50)
      expect(chart.y_ticks.map(&:first)).to eq([ 0.0, 50.0, 100.0 ])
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
    it "shades cells relative to the maximum and leaves missing data blank" do
      chart = described_class.new(label: "x", column_labels: {},
                                  rows: [ { label: "r", cells: [ { value: 0, title: "" }, { value: 50, title: "" }, { value: nil, title: "" } ] } ])
      expect(chart.opacity(50)).to eq(1.0)
      expect(chart.opacity(0)).to eq(0.06)
      expect(chart.opacity(nil)).to be_nil
    end
  end

  it "renders every chart as SVG" do
    view = ApplicationController.new.view_context
    html = view.render(Charts::Sparkline.new(values: [ 1, 2 ], label: "spark"))
    expect(html).to include("<svg", 'aria-label="spark"')
  end
end
