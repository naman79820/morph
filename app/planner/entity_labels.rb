# Looks up the display names for the entity codes in an intent ("kaveri" ->
# "Kaveri Bank") and reports codes that do not exist. This is the database
# step that runs before planning, so the planner itself never queries.
module EntityLabels
  Result = Data.define(:labels, :errors)

  PAYMENT_METHOD_LABELS = { "upi" => "UPI", "card" => "cards", "netbanking" => "netbanking" }.freeze

  # entities: { banks: ["kaveri"], ... }
  # Returns labels as { banks: { "kaveri" => "Kaveri Bank" }, ... }.
  def self.lookup(entities)
    found = {
      banks: Bank.where(code: entities[:banks]).pluck(:code, :name).to_h,
      merchants: Merchant.where(code: entities[:merchants]).pluck(:code, :name).to_h,
      payment_methods: PAYMENT_METHOD_LABELS.slice(*entities[:payment_methods]),
      failure_reasons: FailureReason.where(code: entities[:failure_reasons]).pluck(:code, :label).to_h,
      transaction_refs: Transaction.where(reference: entities[:transaction_refs]).pluck(:reference).index_with(&:itself)
    }
    errors = found.flat_map do |kind, labels|
      (Array(entities[kind]) - labels.keys).map { |code| "entities.#{kind}: unknown code #{code.inspect}" }
    end
    Result.new(labels: found, errors: errors)
  end
end
