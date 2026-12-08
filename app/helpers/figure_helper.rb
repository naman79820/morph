# Large figures and their trends. A figure leads a card: the number at full
# size, the currency and the unit smaller and quieter, so "₹16.7 L" reads as
# one number. The number itself sits in .metric-num, which is what the morph
# controller counts up when it changes.
module FigureHelper
  def big_figure(number, prefix: nil, unit: nil)
    parts = []
    parts << tag.span(prefix, class: "fig-cur") if prefix
    parts << tag.span(number, class: "metric-num")
    parts << tag.span(unit, class: "fig-unit") if unit
    safe_join(parts)
  end

  # Paise as a compact figure: ₹ · 16.7 · L
  def inr_figure(paise)
    match = inr(paise, compact: true).match(/\A(-?)₹([\d.,]+)\s?(Cr|L|K)?\z/)
    big_figure("#{match[1]}#{match[2]}", prefix: "₹", unit: match[3])
  end

  def pct_figure(value, digits: 1)
    return big_figure("–") if value.nil?
    big_figure(pct(value, digits: digits).delete_suffix("%"), unit: "%")
  end

  def count_figure(value) = big_figure(count(value))

  # A change as an arrow, its size and (for screen readers) its direction.
  # Green or red says whether the change is good; the arrow and the words
  # say which way it went, so colour is never the only signal.
  def trend(delta, up_is_good:)
    return tag.span(delta[:text] == "no baseline" ? "No baseline" : "No change", class: "trend-delta is-flat") if delta[:direction] == :flat

    up = delta[:direction] == :up
    arrow = tag.svg(tag.path(d: up ? "M5 1.5 9 8.5H1z" : "M5 8.5 1 1.5h8z"), class: "trend-arrow", viewBox: "0 0 10 10", "aria-hidden": "true")
    tag.span(class: "trend-delta delta #{up == up_is_good ? 'is-good' : 'is-bad'}") do
      safe_join([ arrow, tag.span(up ? "Up " : "Down ", class: "sr-only"), delta[:text].sub(/\A[+-]/, "") ])
    end
  end
end
