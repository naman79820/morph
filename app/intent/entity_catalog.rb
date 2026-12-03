# Every name the intent engine is allowed to recognise: banks, merchants,
# payment methods and failure reasons, each with the phrases people use for
# it. The rules classifier and the LLM both work from this list, so neither
# can produce an entity that does not exist.
class EntityCatalog
  # names: phrases that mean this entity, e.g. ["Kaveri Bank", "Kaveri"].
  Entry = Data.define(:kind, :code, :label, :names)

  PAYMENT_METHODS = {
    "upi" => [ "UPI", [ "upi" ] ],
    "card" => [ "Cards", [ "card", "cards", "credit card", "debit card" ] ],
    "netbanking" => [ "Netbanking", [ "netbanking", "net banking", "internet banking" ] ]
  }.freeze

  # Everyday words for failure reasons, on top of each reason's own label.
  FAILURE_REASON_ALIASES = {
    "UPI_BANK_TIMEOUT" => [ "timeout", "timeouts", "timed out", "bank timeout" ],
    "UPI_PIN_INCORRECT" => [ "wrong pin", "incorrect pin" ],
    "UPI_DAILY_LIMIT" => [ "daily limit", "limit exceeded" ],
    "INSUFFICIENT_FUNDS" => [ "insufficient funds", "low balance" ],
    "CARD_DECLINED_ISSUER" => [ "card declined", "declined" ],
    "CARD_3DS_FAILED" => [ "3ds", "3d secure" ],
    "CARD_EXPIRED" => [ "expired card", "card expired" ],
    "NB_SESSION_TIMEOUT" => [ "session timeout", "session timed out" ],
    "NB_BANK_DOWNTIME" => [ "bank downtime" ],
    "GATEWAY_ERROR" => [ "gateway error" ],
    "RISK_BLOCKED" => [ "risk blocked", "blocked by risk" ]
  }.freeze

  attr_reader :entries

  def self.from_database
    build(banks: Bank.order(:name).to_a, merchants: Merchant.order(:name).to_a, failure_reasons: FailureReason.order(:code).to_a)
  end

  # Builds the catalogue from any objects with the same fields as the
  # models (name, code, short_name, label), so it can be made without a database.
  def self.build(banks:, merchants:, failure_reasons:)
    banks = banks.map do |bank|
      Entry.new(kind: :banks, code: bank.code, label: bank.name, names: [ bank.name, bank.short_name, bank.code ].uniq)
    end
    merchant_entries = merchants.map do |merchant|
      Entry.new(kind: :merchants, code: merchant.code, label: merchant.name,
                names: [ merchant.name, merchant.code.tr("-", " "), short_name(merchant, merchants) ].compact.uniq)
    end
    methods = PAYMENT_METHODS.map { |code, (label, names)| Entry.new(kind: :payment_methods, code: code, label: label, names: names) }
    reasons = failure_reasons.map do |reason|
      Entry.new(kind: :failure_reasons, code: reason.code, label: reason.label,
                names: [ reason.label ] + FAILURE_REASON_ALIASES.fetch(reason.code, []))
    end
    new(banks + merchant_entries + methods + reasons)
  end

  # A merchant's first word, when it is distinctive enough to stand alone:
  # "MetroHop" for MetroHop Tickets, but not "Urban" for Urban Threads.
  def self.short_name(merchant, all)
    first = merchant.name.split.first
    return nil if first.length < 6 || first == merchant.name
    all.count { |other| other.name.split.first == first } == 1 ? first : nil
  end

  def initialize(entries)
    @entries = entries.freeze
    @by_kind = entries.group_by(&:kind)
  end

  def of(kind) = @by_kind.fetch(kind, [])
  def include?(kind, code) = of(kind).any? { |entry| entry.code == code }
  def label(kind, code) = of(kind).find { |entry| entry.code == code }&.label

  # { banks: [{ code:, label: }], ... } for the token editors in the browser.
  def options
    @by_kind.transform_values { |entries| entries.map { |entry| { code: entry.code, label: entry.label } } }
  end
end
