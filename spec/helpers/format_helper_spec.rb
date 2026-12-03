require "rails_helper"

RSpec.describe FormatHelper do
  it "groups digits the Indian way" do
    expect(helper.indian_number(1_234_567)).to eq("12,34,567")
    expect(helper.indian_number(999)).to eq("999")
    expect(helper.indian_number(-100_000)).to eq("-1,00,000")
  end

  it "formats paise as rupees, optionally in lakh and crore" do
    expect(helper.inr(12_345_678)).to eq("₹1,23,457")
    expect(helper.inr(193_000_000, compact: true)).to eq("₹19.3 L")
    expect(helper.inr(2_500_000_000, compact: true)).to eq("₹2.5 Cr")
  end

  it "formats latency, percentages and ages" do
    expect(helper.latency(820)).to eq("820 ms")
    expect(helper.latency(31_274)).to eq("31 s")
    expect(helper.pct(93.46)).to eq("93.5%")
    expect(helper.pct(nil)).to eq("–")
    expect(helper.age(3 * 3600 + 600)).to eq("3 h 10 m")
  end

  it "describes the direction of a change" do
    expect(helper.change(110, 100)).to eq(text: "+10.0%", direction: :up)
    expect(helper.point_change(90.0, 92.5)[:direction]).to eq(:down)
  end
end
