require "rails_helper"

RSpec.describe AlertIntent do
  def intent(**fields)
    described_class.from(title: "Something happened", severity: "warning", metric: "upi_success_rate", **fields)
  end

  it "turns the Kaveri alert into an urgent, inferred investigation of that bank and method" do
    result = described_class.from(title: "Kaveri Bank UPI success rate below 85%", severity: "critical",
                                  metric: "upi_success_rate", bank_code: "kaveri", payment_method: "upi")
    expect(result.to_h).to eq(
      task_type: :investigate, urgency: :high, confidence: 0.9, source: :inferred,
      goal_text: "Alert: Kaveri Bank UPI success rate below 85%",
      time_range: { preset: :today, from: nil, to: nil },
      entities: { banks: [ "kaveri" ], merchants: [], payment_methods: [ "upi" ], failure_reasons: [], transaction_refs: [] }
    )
  end

  it "picks the task from the kind of metric" do
    tasks = %w[card_success_rate upi_p95_latency_ms refund_requests_today held_settlements].map { |metric| intent(metric: metric).task_type }
    expect(tasks).to eq(%i[investigate investigate resolve report])
  end

  it "maps severity to urgency" do
    expect(%w[critical warning info].map { |severity| intent(severity: severity).urgency }).to eq(%i[high normal low])
  end

  it "is more confident the more specific the alert is, and never certain" do
    expect(intent.confidence).to eq(0.5)
    expect(intent(bank_code: "kaveri").confidence).to eq(0.7)
    expect(intent(merchant_code: "urban-threads", payment_method: "card").confidence).to eq(0.8)
    expect(intent(severity: "critical", bank_code: "kaveri", merchant_code: "x", payment_method: "upi").confidence).to eq(0.9)
  end

  it "produces a valid IntentSpec that survives a round trip through JSON" do
    original = intent(bank_code: "kaveri")
    expect(IntentSpec.from_h(JSON.parse(original.to_h.to_json))).to eq(original)
  end

  context "with the seeded data" do
    include_context "with demo data"

    it "reads the seeded Kaveri alert" do
      alert = Alert.critical.find_by!(metric: "upi_success_rate")
      result = described_class.from_alert(alert)
      expect(result.entities).to include(banks: [ "kaveri" ], payment_methods: [ "upi" ])
      expect([ result.task_type, result.urgency, result.confidence ]).to eq([ :investigate, :high, 0.9 ])
    end
  end
end
