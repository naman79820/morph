# A fictional issuer bank. Codes are stable slugs used in IntentSpec entities.
class Bank < ApplicationRecord
  has_many :transactions, dependent: :restrict_with_exception
  has_many :alerts, dependent: :nullify
  has_many :events, dependent: :nullify

  validates :name, :short_name, presence: true
  validates :code, presence: true, uniqueness: true
end
