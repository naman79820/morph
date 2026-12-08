module Charts
  # Smooth lines over time, one per series, optionally filled down to the
  # baseline as an area. The y axis starts at 0 and ends at the first
  # readable value at or above the peak, in 3 or 4 even steps, so the data
  # fills the plot. A gap (nil) breaks the line; it is never drawn as zero.
  #
  # The chart also carries what its hover tooltip shows for each point
  # (see chart_controller.js), so the browser only positions it.
  class Line < Base
    Series = Data.define(:name, :values, :tone, :dashed, :area)

    attr_reader :series, :x_labels, :y_max, :y_step, :label

    # series:       [{ name:, values: [num or nil], tone:, dashed: false, area: false }]
    # x_labels:     { index => "10:00" } shown under the plot
    # y_format:     lambda formatting tick values ("20%")
    # point_labels: one label per point for the tooltip ("11:30 to 12:00")
    # value_format: lambda formatting a value in the tooltip (defaults to y_format)
    def initialize(series:, x_labels:, label:, y_format: ->(v) { v.to_s }, y_max: nil, point_labels: nil, value_format: nil)
      @series = series.map do |s|
        Series.new(name: s[:name], values: s[:values], tone: check_tone!(s[:tone]),
                   dashed: s.fetch(:dashed, false), area: s.fetch(:area, false))
      end
      @x_labels = x_labels
      @label = label
      @y_format = y_format
      @value_format = value_format || y_format
      @point_labels = point_labels
      @points = @series.first&.values&.size.to_i
      peak = @series.flat_map { |s| s.values.compact }.max
      @y_step, @y_max = y_max ? [ y_max / 4.0, y_max ] : nice_scale(peak)
    end

    def path(one_series) = runs(one_series).map { |run| smooth_path(run) }.join(" ")

    # The line closed down to the baseline, for a filled area.
    def area_path(one_series)
      runs(one_series).select { |run| run.size > 1 }.map do |run|
        "#{smooth_path(run)} L#{fmt(run.last[0])} 100 L#{fmt(run.first[0])} 100 Z"
      end.join(" ")
    end

    # Gridlines from 0 to the top: [[percent from top, label]], top first.
    def y_ticks
      count = (y_max / y_step).round
      (0..count).map { |k| y_step * k }.reverse.map { |value| [ y_for(value), @y_format.call(clean(value)) ] }
    end

    # Horizontal position (percent) of an x label at a point index.
    def x_percent(index) = 100.0 * index / [ @points - 1, 1 ].max

    # What the tooltip shows at each point, with where each series' marker sits.
    def tooltip
      {
        labels: Array.new(@points) { |i| @point_labels&.at(i) || x_labels[i] || "" },
        series: series.map do |s|
          { name: s.name, tone: s.tone,
            text: s.values.map { |v| v.nil? ? "no data" : @value_format.call(v) },
            y: s.values.map { |v| v.nil? ? nil : y_for(v).round(2) } }
        end
      }
    end

    def gradient_id(one_series) = "area-#{object_id}-#{series.index(one_series)}"

    private

    def y_for(value) = 100 - (100.0 * [ value, @y_max ].min / @y_max)

    # The series as runs of consecutive points with data: [[[x, y], ...], ...].
    def runs(one_series)
      step = 100.0 / [ @points - 1, 1 ].max
      one_series.values.each_with_index.chunk_while { |(a, _), (b, _)| !a.nil? && !b.nil? }
                .reject { |run| run.first.first.nil? }
                .map { |run| run.map { |value, i| [ (i * step).round(3), y_for(value).round(3) ] } }
    end
  end
end
