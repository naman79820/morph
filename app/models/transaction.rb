# One payment attempt. A customer retry is a separate row linked by retry_of.
class Transaction < ApplicationRecord
  PAYMENT_METHODS = %w[upi card netbanking].freeze
  STATUSES = %w[success failed pending].freeze

  belongs_to :merchant
  belongs_to :bank
  belongs_to :failure_reason, optional: true
  belongs_to :settlement, optional: true
  belongs_to :retry_of, class_name: "Transaction", optional: true
  has_many :retries, class_name: "Transaction", foreign_key: :retry_of_id,
                     inverse_of: :retry_of, dependent: :nullify
  has_many :refunds, foreign_key: :payment_id, inverse_of: :payment, dependent: :restrict_with_exception

  enum :payment_method, PAYMENT_METHODS.index_with(&:itself), validate: true
  enum :status, STATUSES.index_with(&:itself), validate: true

  validates :reference, presence: true, uniqueness: true
  validates :amount_paise, numericality: { only_integer: true, greater_than: 0 }
  validates :latency_ms, numericality: { only_integer: true, greater_than_or_equal_to: 0 }
  validates :failure_reason, presence: true, if: :failed?

  scope :between, ->(from, to) { where(occurred_at: from...to) }
  scope :for_bank_codes, ->(codes) { joins(:bank).where(banks: { code: codes }) }
  scope :with_reason_codes, ->(codes) { joins(:failure_reason).where(failure_reasons: { code: codes }) }
end
