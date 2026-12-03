module Charts
  # Multi-series line chart with a y axis (0..nice max) and sparse x labels.
  class Line < Base
    Series = Data.define(:name, :values, :tone, :dashed)

    attr_reader :series, :x_labels, :y_max, :label

    # series:   [{ name:, values: [num or nil], tone:, dashed: false }]
    # x_labels: { index => "10:00" } shown under the plot
    # y_format: lambda formatting tick values
    def initialize(series:, x_labels:, label:, y_format: ->(v) { v.to_s }, y_max: nil)
      @series = series.map do |s|
        Series.new(name: s[:name], values: s[:values], tone: check_tone!(s[:tone]), dashed: s.fetch(:dashed, false))
      end
      @x_labels = x_labels
      @label = label
      @y_format = y_format
      @points = @series.first&.values&.size.to_i
      @y_max = y_max || nice_ceiling(@series.flat_map { |s| s.values.compact }.max)
    end

    def path(one_series)
      step = 100.0 / [ @points - 1, 1 ].max
      pen_down = false
      one_series.values.each_with_index.filter_map do |value, i|
        if value.nil?
          pen_down = false
          next
        end
        command = pen_down ? "L" : "M"
        pen_down = true
        "#{command}#{fmt(i * step)} #{fmt(y_for(value))}"
      end.join(" ")
    end

    # Three gridlines: 0, half and max. Returns [[percent from top, label]].
    def y_ticks
      [ 1.0, 0.5, 0.0 ].map { |f| [ (1 - f) * 100, @y_format.call(@y_max * f) ] }
    end

    # Horizontal position (percent) of an x label at a point index.
    def x_percent(index) = 100.0 * index / [ @points - 1, 1 ].max

    private

    def y_for(value) = 100 - (100.0 * [ value, @y_max ].min / @y_max)
  end
end
