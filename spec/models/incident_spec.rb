require "rails_helper"

# The planted incident must be discoverable from the data alone: Kaveri
# Bank's UPI timeouts spike between 11:40 and 12:10 IST on the demo day,
# while other banks and other times stay quiet.
RSpec.describe "Planted incident in the demo data", type: :model do
  include_context "with demo data"

  let(:day) { DemoDataSupport::DEMO_DAY }
  let(:window) { DemoData::Generator.incident_window(day) }
  let(:timeouts) { Transaction.failed.upi.with_reason_codes("UPI_BANK_TIMEOUT") }

  def kaveri_timeouts(from, to) = timeouts.for_bank_codes("kaveri").between(from, to).count

  it "spikes Kaveri UPI timeouts at least 8x over the same-length baseline that morning" do
    in_window = kaveri_timeouts(window.begin, window.end)
    baseline_windows = (8..10).flat_map { |h| [ 0, 30 ].map { |m| day.in_time_zone.change(hour: h, min: m) } }
    baseline = baseline_windows.sum { |from| kaveri_timeouts(from, from + 30.minutes) } / baseline_windows.size.to_f

    expect(in_window).to be >= 15
    expect(in_window).to be >= 8 * [ baseline, 1.0 ].max
  end

  it "fails most Kaveri UPI payments inside the window" do
    scope = Transaction.upi.for_bank_codes("kaveri").between(window.begin, window.end)
    expect(DashboardContext.success_rate(scope)).to be < 60
  end

  it "does not spike timeouts at any other bank in the window" do
    others = timeouts.between(window.begin, window.end).joins(:bank).where.not(banks: { code: "kaveri" })
    expect(others.count).to be <= 2
  end

  it "raises a critical alert whose measured value breaches its threshold" do
    alert = Alert.critical.find_by!(metric: "upi_success_rate")
    expect(alert.bank.code).to eq("kaveri")
    expect(alert.observed).to be < alert.threshold
    expect(window).to cover(alert.triggered_at)
  end

  it "records the bank's own status notice in the events feed" do
    notice = Event.bank_status.where(bank: Bank.find_by!(code: "kaveri")).order(:occurred_at).first
    expect(notice.occurred_at).to be < window.begin
    expect(notice.title).to include("UPI switch")
  end
end
