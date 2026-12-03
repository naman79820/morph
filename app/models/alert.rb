# A monitoring alert. `simulated` marks alerts raised by the demo's
# simulation control rather than by the seeded data.
class Alert < ApplicationRecord
  SEVERITIES = %w[info warning critical].freeze
  STATUSES = %w[open acknowledged resolved].freeze

  belongs_to :bank, optional: true
  belongs_to :merchant, optional: true

  enum :severity, SEVERITIES.index_with(&:itself), validate: true
  enum :status, STATUSES.index_with(&:itself), validate: true

  validates :title, :metric, :triggered_at, presence: true
end
