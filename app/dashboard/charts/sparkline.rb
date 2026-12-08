module Charts
  # A single-series trend line with no axes, for KPI tiles. It is drawn
  # only from the first value to the last one there is (a gap is bridged,
  # never dropped to zero) and ends in a dot on the latest value, so the
  # line stops cleanly where the data stops.
  class Sparkline < Base
    WIDTH = 100.0
    HEIGHT = 40.0
    PAD = 4.0 # room for the end dot inside the box

    attr_reader :label, :tone

    # values: numbers, nil where there is no data
    def initialize(values:, label:, tone: :accent)
      @values = values
      @label = label
      @tone = check_tone!(tone)
    end

    # [[x, y], ...] in a 100 x 40 box, one per value that exists.
    def points
      @points ||= begin
        present = @values.each_with_index.reject { |value, _| value.nil? }
        if present.size < 2
          []
        else
          low, high = present.map(&:first).minmax.map(&:to_f)
          range = (high - low).nonzero? || 1.0
          last = [ @values.size - 1, 1 ].max
          present.map do |value, i|
            [ (i * WIDTH / last).round(2), (HEIGHT - PAD - ((value - low) / range * (HEIGHT - (2 * PAD)))).round(2) ]
          end
        end
      end
    end

    def path = smooth_path(points)

    # Where the line ends: the latest value.
    def end_point = points.last
  end
end
