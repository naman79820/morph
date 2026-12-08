# Markup for the home page's motion. Every helper writes the final text in
# full; the animation only decides when each piece becomes visible, so with
# no motion (or no JavaScript) the page reads the same.
module HomeHelper
  # Words that rise in one after another. The gaps shrink as the line goes
  # on (delay grows with i^0.75), so it reads as one gesture rather than a
  # metronome. Returns the spans and the next index, to continue a line.
  def rising_words(text, from: 0, step: 64, start: 0)
    words = text.split
    spans = words.each_with_index.map do |word, i|
      delay = start + (step * ((from + i)**0.75)).round
      tag.span(word, class: "word", style: "--d: #{delay}ms")
    end
    [ safe_join(spans, " "), from + words.size ]
  end

  # A goal "typed" into the command bar: one span per character, each with
  # the moment it appears. Spaces and the ends of words take a little longer,
  # as they do when someone types. Fixed rhythm, no randomness.
  # Returns the spans and the time the whole goal takes, in ms.
  def typed_chars(text)
    at = 0
    spans = text.chars.each_with_index.map do |char, i|
      at += 30 + (char == " " ? 46 : 0) + ((i * 7) % 5) * 5
      tag.span(char, class: "ghost-ch", style: "--t: #{at}ms")
    end
    [ safe_join(spans), at ]
  end

  # A figure that counts up once, as an odometer: each digit is a column of
  # 0 to 9 that slides (transform only) to its value. The real number is
  # beside it for assistive technology; the columns are hidden from it.
  def odometer(number)
    text = number_with_delimiter(number)
    digits = text.chars.each_with_index.map do |char, i|
      if char.match?(/\d/)
        tag.span(class: "odo-digit", style: "--n: #{char}; --i: #{i}") { tag.span(safe_join((0..9).map { |d| tag.span(d) }), class: "odo-strip") }
      else
        tag.span(char, class: "odo-sep")
      end
    end
    tag.span(safe_join(digits), class: "odo", aria: { hidden: true }) + tag.span(text, class: "sr-only")
  end

  # A miniature card's line (MiniPreview#series, 0..1): an SVG that stretches
  # to the card, with a light fill under it. A gap in the data breaks the line.
  def mini_line(series)
    step = 100.0 / (series.size - 1)
    runs = series.each_with_index.chunk_while { |(a, _), (b, _)| a && b }.select { |run| run.first.first }
    paths = runs.map do |run|
      points = run.map { |value, i| "#{(i * step).round(2)},#{(38 - value * 34).round(2)}" }
      [ "M#{points.join(' L')}", "M#{points.first.split(',').first},40 L#{points.join(' L')} L#{points.last.split(',').first},40 Z" ]
    end
    tag.svg(class: "cell-line", viewBox: "0 0 100 40", preserveAspectRatio: "none") do
      safe_join(paths.map { |line, area| tag.path(d: area, class: "cell-line-area") + tag.path(d: line, class: "cell-line-stroke") })
    end
  end

  # A heatmap row as one gradient of hard stops, a shade per hour, so a
  # bank's 18 hours are one element.
  def heat_style(shades)
    width = 100.0 / shades.size
    stops = shades.each_with_index.map do |shade, i|
      "color-mix(in srgb, var(--danger) #{(8 + shade * 80).round}%, var(--surface)) #{(i * width).round(2)}% #{((i + 1) * width).round(2)}%"
    end
    "background: linear-gradient(90deg, #{stops.join(', ')})"
  end

  # One custom property per number per layout, for a miniature's card:
  # --x0: …; --y0: …; … --o3: ….
  def frame_style(frames, names)
    frames.each_with_index.flat_map { |numbers, k| names.zip(numbers).map { |name, number| "--#{name}#{k}: #{number}" } }.join("; ")
  end
end
