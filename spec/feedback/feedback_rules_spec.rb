require "rails_helper"

RSpec.describe FeedbackRules do
  it "raises a weight by 0.15 for a pin and lowers it by 0.15 for a dismissal" do
    expect(described_class.after_pin(1.0)).to eq(1.15)
    expect(described_class.after_dismiss(1.0)).to eq(0.85)
  end

  it "stops at the bounds: four pins reach 1.5 and a fifth changes nothing" do
    weights = (1..5).each_with_object([ 1.0 ]) { |_, all| all << described_class.after_pin(all.last) }
    expect(weights).to eq([ 1.0, 1.15, 1.3, 1.45, 1.5, 1.5 ])
    expect((1..6).reduce(1.0) { |weight, _| described_class.after_dismiss(weight) }).to eq(0.5)
  end

  it "never leaves 0.5..1.5 under any sequence of feedback" do
    random = Random.new(5)
    200.times do
      weight = 1.0
      bonus = 0.0
      40.times do
        case random.rand(3)
        when 0 then weight = described_class.after_pin(weight)
        when 1 then weight = described_class.after_dismiss(weight)
        else weight, bonus = described_class.after_dwell(weight, bonus, random.rand(0..90))
        end
        expect(weight).to be_between(0.5, 1.5)
        expect(bonus).to be_between(0.0, 0.2)
      end
    end
  end

  describe "dwell" do
    it "adds 0.05 for a look of 10 seconds or more, and nothing for a shorter one" do
      expect(described_class.after_dwell(1.0, 0.0, 10)).to eq([ 1.05, 0.05 ])
      expect(described_class.after_dwell(1.0, 0.0, 9)).to eq([ 1.0, 0.0 ])
    end

    it "can add at most 0.2 in total, however long or often a widget is looked at" do
      weight = 1.0
      bonus = 0.0
      10.times { weight, bonus = described_class.after_dwell(weight, bonus, 60) }
      expect([ weight, bonus ]).to eq([ 1.2, 0.2 ])
    end

    it "leaves pins free to raise the weight beyond what dwell added" do
      weight, bonus = 1.2, 0.2
      weight, bonus = described_class.after_dwell(weight, bonus, 60)
      expect(weight).to eq(1.2)
      expect(described_class.after_pin(weight)).to eq(1.35)
      expect(bonus).to eq(0.2)
    end

    it "does not count dwell that a weight at its ceiling could not take" do
      expect(described_class.after_dwell(1.5, 0.0, 60)).to eq([ 1.5, 0.0 ])
    end
  end
end
