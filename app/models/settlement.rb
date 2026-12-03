# A merchant payout for one business date: gross - fees - refunds = net.
class Settlement < ApplicationRecord
  STATUSES = %w[scheduled settled held].freeze

  belongs_to :merchant
  has_many :transactions, dependent: :nullify

  enum :status, STATUSES.index_with(&:itself), validate: true

  validates :business_date, presence: true, uniqueness: { scope: :merchant_id }
  validates :hold_reason, presence: true, if: :held?
end
