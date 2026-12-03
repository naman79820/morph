# The demo runs on synthetic data pinned to one "demo day". Everything that
# says "today" in the app means Demo.today, never the wall clock, so a database
# seeded yesterday still tells the same story.
module Demo
  # Payments data stops at this time on the demo day ("data as of").
  CUTOFF_HOUR = 18

  module_function

  # The latest day that has transactions, in the app time zone.
  def today
    latest = Transaction.maximum(:occurred_at)
    latest ? latest.in_time_zone.to_date : Time.zone.today
  end

  # The moment the synthetic data ends on the demo day.
  def now
    today.in_time_zone.change(hour: CUTOFF_HOUR)
  end
end
