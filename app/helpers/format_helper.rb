# Number and time formatting for an Indian payments console: rupees with
# lakh/crore grouping, percentages, latencies and IST clock times.
module FormatHelper
  # 1234567 -> "12,34,567" (Indian digit grouping)
  def indian_number(integer)
    sign = integer.negative? ? "-" : ""
    digits = integer.abs.to_s
    return sign + digits if digits.size <= 3

    head = digits[0...-3].reverse.scan(/\d{1,2}/).join(",").reverse
    "#{sign}#{head},#{digits[-3..]}"
  end

  # Paise -> "₹12,34,567" or, compact, "₹12.3 L" / "₹1.24 Cr".
  def inr(paise, compact: false)
    rupees = paise.to_i / 100.0
    return "₹#{indian_number(rupees.round)}" unless compact

    if rupees.abs >= 1_00_00_000 then "₹#{trim(rupees / 1_00_00_000, 2)} Cr"
    elsif rupees.abs >= 1_00_000 then "₹#{trim(rupees / 1_00_000, 1)} L"
    elsif rupees.abs >= 1_000 then "₹#{trim(rupees / 1_000, 1)} K"
    else "₹#{rupees.round}"
    end
  end

  def count(integer) = indian_number(integer.to_i)

  # A plain measured figure: 31274.0 -> "31,274", 45.5 -> "45.5"
  def figure(value)
    value = value.to_f
    value.abs >= 1000 ? indian_number(value.round) : trim(value, 1)
  end

  def pct(value, digits: 1)
    value.nil? ? "–" : "#{trim(value, digits)}%"
  end

  # Milliseconds -> "820 ms" / "1.4 s" / "31 s"
  def latency(ms)
    return "–" if ms.nil?
    return "#{ms.round} ms" if ms < 1_000
    seconds = ms / 1000.0
    seconds < 10 ? "#{trim(seconds, 1)} s" : "#{seconds.round} s"
  end

  def clock(time) = time.in_time_zone.strftime("%H:%M")

  # A short "when" for feeds: the clock time today, otherwise "2 Dec 14:05".
  def stamp(time, day:)
    time.to_date == day ? clock(time) : time.strftime("%-d %b %H:%M")
  end

  # Seconds -> "45 m", "3 h 10 m", "2 d 4 h"
  def age(seconds)
    minutes = (seconds / 60).floor
    return "#{minutes} m" if minutes < 60
    hours, minutes = minutes.divmod(60)
    return "#{hours} h #{minutes} m" if hours < 24
    days, hours = hours.divmod(24)
    "#{days} d #{hours} h"
  end

  # Change vs a previous value as { text: "+4.2%", direction: :up/:down/:flat }.
  def change(current, previous)
    return { text: "no baseline", direction: :flat } if previous.to_f.zero?
    delta = 100.0 * (current - previous) / previous
    direction = if delta.abs < 0.05 then :flat
    elsif delta.positive? then :up
    else :down
    end
    { text: format("%+.1f%%", delta), direction: direction }
  end

  # Change in percentage points, for rates: "-2.3 pp"
  def point_change(current, previous)
    return { text: "no baseline", direction: :flat } if current.nil? || previous.nil?
    delta = current - previous
    { text: format("%+.1f pp", delta), direction: delta.abs < 0.05 ? :flat : (delta.positive? ? :up : :down) }
  end

  private

  # Rounds and drops a trailing ".0": 12.0 -> "12", 12.34 -> "12.3"
  def trim(value, digits)
    rounded = value.round(digits)
    rounded == rounded.to_i ? rounded.to_i.to_s : rounded.to_s
  end
end
