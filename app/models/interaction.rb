# One thing a visitor did, kept as a plain log.
class Interaction < ApplicationRecord
  KINDS = %w[pin unpin restore dismiss dwell token_edit].freeze

  belongs_to :visitor

  validates :kind, inclusion: { in: KINDS }
  before_create { self.created_at ||= Time.current }
end
