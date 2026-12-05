# An anonymous visitor: one browser, known only by a random token in a
# signed cookie. Holds what Morph has learned from them.
#
# Task timer runs hang off the visitor in their own table, and
# forget_feedback! deliberately removes only feedback: a reset never
# deletes a recorded run.
class Visitor < ApplicationRecord
  has_many :widget_feedbacks, dependent: :delete_all
  has_many :interactions, dependent: :delete_all
  has_many :timer_runs, dependent: :delete_all

  # Uniqueness is enforced by the database index, which lets
  # create_or_find_by! cope with two first requests arriving together.
  validates :token, presence: true
  validates :profile, inclusion: { in: LayoutPlanner::PROFILES.map(&:to_s) }

  # What the layout planner needs for one task type:
  # { weights: { widget_id => Float }, pinned: [widget_id], dismissed: [widget_id] }
  def feedback_for(task_type)
    rows = widget_feedbacks.where(task_type: task_type.to_s).to_a
    {
      weights: rows.to_h { |row| [ row.widget_id, row.weight.to_f ] },
      pinned: rows.select(&:pinned).map(&:widget_id),
      dismissed: rows.select(&:dismissed).map(&:widget_id)
    }
  end

  # "Reset what Morph has learned": pins, dismissals, weights and the log.
  def forget_feedback!
    transaction do
      widget_feedbacks.delete_all
      interactions.delete_all
    end
  end
end
