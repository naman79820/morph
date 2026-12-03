# Why a payment attempt failed, grouped by whose side the failure is on.
class FailureReason < ApplicationRecord
  CATEGORIES = %w[bank network customer merchant].freeze

  has_many :transactions, dependent: :restrict_with_exception

  validates :code, presence: true, uniqueness: true
  validates :label, presence: true
  validates :category, inclusion: { in: CATEGORIES }
end
