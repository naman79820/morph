# An entry in the operational events feed: deploys, bank notices, config changes.
class Event < ApplicationRecord
  KINDS = %w[deploy bank_status config alert note].freeze

  belongs_to :bank, optional: true
  belongs_to :merchant, optional: true

  enum :kind, KINDS.index_with(&:itself), validate: true

  validates :source, :title, :occurred_at, presence: true
end
