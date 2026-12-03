require "rails_helper"

RSpec.describe DemoData::Generator do
  let(:day) { DemoDataSupport::DEMO_DAY }

  # A fingerprint of every generated row that matters.
  def fingerprint
    [
      Transaction.order(:id).pluck(:reference, :status, :amount_paise, :latency_ms, :occurred_at, :retry_of_id),
      Refund.order(:id).pluck(:payment_id, :amount_paise, :status),
      Settlement.order(:id).pluck(:merchant_id, :net_paise, :status)
    ].hash
  end

  it "produces identical data for the same seed and demo day" do
    described_class.new(day: day).run!
    first = fingerprint
    described_class.new(day: day).run!
    expect(fingerprint).to eq(first)
  end

  it "produces a few thousand transactions across all three methods" do
    summary = described_class.new(day: day).run!
    expect(summary[:transactions]).to be_between(5_000, 12_000)
    expect(Transaction.distinct.pluck(:payment_method)).to match_array(%w[upi card netbanking])
  end

  it "stops the demo day's data at the cutoff hour" do
    described_class.new(day: day).run!
    expect(Transaction.maximum(:occurred_at)).to be < day.in_time_zone.change(hour: Demo::CUTOFF_HOUR)
    expect(Demo.today).to eq(day)
  end

  it "keeps settlements consistent: net = gross - fees - refunds" do
    described_class.new(day: day).run!
    expect(Settlement.where("net_paise <> gross_paise - fees_paise - refunds_paise")).to be_empty
  end
end
