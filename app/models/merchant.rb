# A fictional merchant taking payments through the gateway.
class Merchant < ApplicationRecord
  RISK_TIERS = %w[low standard elevated].freeze

  has_many :transactions, dependent: :restrict_with_exception
  has_many :refunds, dependent: :restrict_with_exception
  has_many :settlements, dependent: :restrict_with_exception
  has_many :alerts, dependent: :nullify

  validates :name, :category, :city, presence: true
  validates :code, presence: true, uniqueness: true
  validates :risk_tier, inclusion: { in: RISK_TIERS }
end
