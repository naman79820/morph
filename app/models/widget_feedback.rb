# What one visitor has taught Morph about one widget for one task type, or
# for the dashboard itself (task type "dashboard": brought back or hidden).
class WidgetFeedback < ApplicationRecord
  belongs_to :visitor

  validates :task_type, inclusion: { in: Widgets::FEEDBACK_SCOPES.map(&:to_s) }
  validates :widget_id, presence: true, uniqueness: { scope: %i[visitor_id task_type] }
  validates :weight, numericality: { greater_than_or_equal_to: FeedbackRules::WEIGHT_RANGE.min,
                                     less_than_or_equal_to: FeedbackRules::WEIGHT_RANGE.max }
  validates :dwell_bonus, numericality: { greater_than_or_equal_to: 0, less_than_or_equal_to: FeedbackRules::DWELL_CAP }
end
