# A refund against a payment. auto_reversal refunds are raised by the system
# when a customer was debited but the payment itself failed.
#
# The association is called `payment`, not `transaction`, because
# ActiveRecord::Base#transaction already exists and must not be overridden.
class Refund < ApplicationRecord
  STATUSES = %w[pending processing completed failed].freeze
  KINDS = %w[customer auto_reversal].freeze

  belongs_to :payment, class_name: "Transaction", inverse_of: :refunds
  belongs_to :merchant

  enum :status, STATUSES.index_with(&:itself), validate: true
  enum :kind, KINDS.index_with(&:itself), validate: true

  validates :amount_paise, numericality: { only_integer: true, greater_than: 0 }
  validates :reason, :requested_at, presence: true

  scope :unresolved, -> { where(status: %w[pending processing]) }
end
