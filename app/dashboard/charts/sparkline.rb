module Charts
  # A single-series trend line with no axes, for KPI tiles.
  class Sparkline < Base
    attr_reader :label, :tone

    # values: numbers (nil = gap, drawn as a break in the line)
    def initialize(values:, label:, tone: :accent)
      @values = values
      @label = label
      @tone = check_tone!(tone)
    end

    # SVG path in a 100x30 box. Gaps (nil) start a new subpath.
    def path
      present = @values.compact
      return "" if present.size < 2

      low = [ present.min, 0 ].min.to_f
      high = present.max.to_f
      range = (high - low).nonzero? || 1.0
      step = 100.0 / (@values.size - 1)
      pen_down = false
      @values.each_with_index.filter_map do |value, i|
        if value.nil?
          pen_down = false
          next
        end
        y = 29 - ((value - low) / range * 27)
        command = pen_down ? "L" : "M"
        pen_down = true
        "#{command}#{fmt(i * step)} #{fmt(y)}"
      end.join(" ")
    end
  end
end
