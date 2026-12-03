# Seeds the synthetic dataset once for a group of examples (it takes a
# couple of seconds) and wipes it afterwards. The demo day is pinned so
# expectations never depend on the date the suite runs.
module DemoDataSupport
  DEMO_DAY = Date.new(2026, 12, 3)
end

RSpec.shared_context "with demo data" do
  before(:context) { DemoData::Generator.new(day: DemoDataSupport::DEMO_DAY).run! }
  after(:context) { DemoData::Generator.wipe! }
end
