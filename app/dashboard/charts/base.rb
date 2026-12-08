module Charts
  # The shared chart pieces (Sparkline, Line, Bars, Heatmap) are small
  # objects that compute geometry in Ruby and render an SVG partial from
  # app/views/charts. Widgets never draw their own SVG.
  #
  # Plot areas use viewBox 0..100 with preserveAspectRatio="none" so they
  # stretch to any container width; strokes use vector-effect so lines stay
  # crisp. Text labels are HTML around the SVG so they never get stretched.
  # A smooth curve stays smooth when stretched, because stretching a cubic
  # curve along each axis is the same as drawing it from stretched points.
  class Base
    TONES = %i[accent series_b series_c danger warn ok ink muted faint].freeze

    def render_in(view_context)
      view_context.render(partial: "charts/#{self.class.name.demodulize.underscore}", locals: { chart: self })
    end

    private

    def check_tone!(tone)
      raise ArgumentError, "unknown tone #{tone}" unless TONES.include?(tone)
      tone
    end

    # Rounds a maximum up to a readable axis value (1, 2, 2.5 or 5 x 10^n).
    def nice_ceiling(value)
      return 1 if value.nil? || value <= 0
      magnitude = 10**Math.log10(value).floor
      [ 1, 2, 2.5, 5, 10 ].map { |step| step * magnitude }.find { |candidate| candidate >= value }
    end

    # An axis that fits its data: [step, top], where top is the first
    # readable value at or above the peak, reached in 3 or 4 even steps
    # (a step is 1, 2, 2.5 or 5 times a power of ten). 74 gives [20, 80],
    # 33.3 gives [10, 40], 9 gives [2.5, 10].
    def nice_scale(peak)
      return [ 0.25, 1 ] if peak.nil? || peak <= 0
      magnitude = 10.0**Math.log10(peak).floor
      [ 0.25, 0.5, 1, 2, 2.5, 5 ].each do |factor|
        step = factor * magnitude
        [ 3, 4 ].each { |count| return [ clean(step), clean(step * count) ] if step * count >= peak }
      end
      [ clean(magnitude * 10), clean(magnitude * 10) ]
    end

    def clean(value) = value == value.round ? value.round : value.round(4)

    # A smooth SVG path through points ([[x, y], ...], x increasing), by
    # monotone cubic interpolation (Fritsch-Carlson): it never overshoots
    # the data, so the curve cannot invent a peak or a dip that is not there.
    def smooth_path(points)
      return "" if points.empty?
      return "M#{fmt(points[0][0])} #{fmt(points[0][1])}" if points.size == 1
      return points.each_with_index.map { |(x, y), i| "#{i.zero? ? 'M' : 'L'}#{fmt(x)} #{fmt(y)}" }.join(" ") if points.size == 2

      tangents = monotone_tangents(points)
      path = [ "M#{fmt(points[0][0])} #{fmt(points[0][1])}" ]
      points.each_cons(2).with_index do |((x0, y0), (x1, y1)), i|
        third = (x1 - x0) / 3.0
        path << "C#{fmt(x0 + third)} #{fmt(y0 + (tangents[i] * third))} " \
                "#{fmt(x1 - third)} #{fmt(y1 - (tangents[i + 1] * third))} #{fmt(x1)} #{fmt(y1)}"
      end
      path.join(" ")
    end

    def monotone_tangents(points)
      slopes = points.each_cons(2).map { |(x0, y0), (x1, y1)| (y1 - y0) / (x1 - x0).to_f }
      tangents = [ slopes.first ] + slopes.each_cons(2).map { |a, b| (a * b) <= 0 ? 0.0 : (a + b) / 2.0 } + [ slopes.last ]
      slopes.each_with_index do |slope, i|
        if slope.zero?
          tangents[i] = tangents[i + 1] = 0.0
          next
        end
        a = tangents[i] / slope
        b = tangents[i + 1] / slope
        length = (a * a) + (b * b)
        next unless length > 9

        scale = 3 / Math.sqrt(length)
        tangents[i] = scale * a * slope
        tangents[i + 1] = scale * b * slope
      end
      tangents
    end

    def fmt(value) = value.to_f.round(2).to_s
  end
end
