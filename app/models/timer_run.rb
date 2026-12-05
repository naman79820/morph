# One timed attempt at the flagship investigation: find the root cause of
# today's failed payments, either on the static dashboard or in the morphed
# workspace. The browser measures the seconds and counts the clicks; the
# server checks the answer against the incident planted in the demo data.
#
# Every row is a run a visitor really performed. Nothing here is seeded.
class TimerRun < ApplicationRecord
  MODES = { "dashboard" => "Static dashboard", "workspace" => "Morphed workspace" }.freeze
  MAX_DURATION_MS = 30 * 60 * 1000

  belongs_to :visitor

  validates :mode, inclusion: { in: MODES.keys }
  validates :clicks, numericality: { only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: 2000 }
  validates :duration_ms, numericality: { only_integer: true, greater_than: 0, less_than_or_equal_to: MAX_DURATION_MS }
  validates :answer_bank, :answer_method, presence: true

  before_validation { self.correct = right_answer? }

  scope :correct, -> { where(correct: true) }

  def seconds = duration_ms / 1000.0
  def mode_label = MODES.fetch(mode)

  # The planted incident: Kaveri Bank's UPI payments timing out.
  def right_answer?
    answer_bank == DemoData::Generator::INCIDENT_BANK && answer_method == DemoData::Generator::INCIDENT_METHOD
  end

  # Averages per mode over the runs that named the right cause:
  # { "dashboard" => { runs:, correct:, seconds:, clicks: }, ... }
  # seconds and clicks are nil until a mode has a correct run.
  def self.summary(runs)
    MODES.keys.index_with do |mode|
      all = runs.select { |run| run.mode == mode }
      right = all.select(&:correct)
      {
        runs: all.size, correct: right.size,
        seconds: right.empty? ? nil : right.sum(&:seconds) / right.size,
        clicks: right.empty? ? nil : right.sum(&:clicks).to_f / right.size
      }
    end
  end
end
