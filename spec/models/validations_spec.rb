require "rails_helper"

RSpec.describe "Model validations", type: :model do
  let(:bank) { Bank.create!(name: "Test Bank", code: "test", short_name: "Test") }
  let(:merchant) { Merchant.create!(name: "Test Shop", code: "test-shop", category: "food", city: "Pune") }

  it "requires a failure reason on a failed transaction" do
    payment = Transaction.new(reference: "PAY-1", merchant: merchant, bank: bank, payment_method: "upi",
                              status: "failed", amount_paise: 1_000, latency_ms: 900, customer_ref: "cus_1",
                              occurred_at: Time.current)
    expect(payment).not_to be_valid
    expect(payment.errors[:failure_reason]).to be_present
  end

  it "rejects unknown payment methods" do
    payment = Transaction.new(payment_method: "cheque")
    expect(payment).not_to be_valid
    expect(payment.errors[:payment_method]).to be_present
  end

  it "requires a hold reason on a held settlement" do
    settlement = Settlement.new(merchant: merchant, business_date: Date.current, status: "held")
    expect(settlement).not_to be_valid
    expect(settlement.errors[:hold_reason]).to be_present
  end
end
