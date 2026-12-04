require "rails_helper"

RSpec.describe DemoData::Generator, ".needed?" do
  let(:day) { DemoDataSupport::DEMO_DAY }

  it "is needed when the database is empty" do
    expect(described_class.needed?(day)).to be(true)
  end

  it "is not needed once the data for that day is loaded, and is needed again for another day" do
    described_class.new(day: day).run!
    expect(described_class.needed?(day)).to be(false)
    expect(described_class.needed?(day + 1)).to be(true)
  end

  it "keeps visitors and what they taught Morph when the demo data is reloaded" do
    visitor = Visitor.create!(token: SecureRandom.uuid)
    visitor.widget_feedbacks.create!(task_type: "investigate", widget_id: "alerts", pinned: true)
    described_class.new(day: day).run!
    expect(visitor.reload.widget_feedbacks.count).to eq(1)
  end
end
