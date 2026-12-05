module Charts
  # The four shared chart pieces (Sparkline, Bars, Line, Heatmap) are small
  # objects that compute geometry in Ruby and render an SVG partial from
  # app/views/charts. Widgets never draw their own SVG.
  #
  # Plot areas use viewBox 0..100 with preserveAspectRatio="none" so they
  # stretch to any container width; strokes use vector-effect so lines stay
  # crisp. Text labels are HTML around the SVG so they never get stretched.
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

    def fmt(value) = value.round(2).to_s
  end
end
