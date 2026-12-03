# Stores one piece of feedback from a visitor and logs it.
class FeedbackRecorder
  def initialize(visitor)
    @visitor = visitor
  end

  # action: pin | restore | unpin | dismiss. goal: the goal text on screen.
  def widget_action(action, task_type:, widget_id:, goal: nil)
    row = row_for(task_type, widget_id)
    case action
    when "pin", "restore" then row.assign_attributes(pinned: true, dismissed: false, weight: FeedbackRules.after_pin(row.weight))
    when "dismiss" then row.assign_attributes(pinned: false, dismissed: true, weight: FeedbackRules.after_dismiss(row.weight))
    when "unpin" then row.pinned = false # the weight keeps what the pin taught
    end
    row.save!
    log(action, task_type: task_type, widget_id: widget_id, goal: goal, details: { weight: row.weight.to_f })
    row
  end

  # seconds_by_widget: { widget_id => seconds on screen }. run: an id the
  # browser makes up each time a goal runs, so a widget earns at most one
  # dwell step per run however often the browser reports.
  def dwell(task_type:, run:, seconds_by_widget:, goal: nil)
    already = @visitor.interactions.where(kind: "dwell").where("details->>'run' = ?", run).pluck(:widget_id)
    seconds_by_widget.each do |widget_id, seconds|
      next if already.include?(widget_id) || seconds < FeedbackRules::DWELL_MIN_SECONDS

      row = row_for(task_type, widget_id)
      row.weight, row.dwell_bonus = FeedbackRules.after_dwell(row.weight, row.dwell_bonus, seconds)
      row.save!
      log("dwell", task_type: task_type, widget_id: widget_id, goal: goal,
                   details: { run: run, seconds: seconds, weight: row.weight.to_f })
    end
  end

  # A token edited in the command bar: logged, it teaches no weight.
  def token_edit(task_type:, goal:, token:, from:, to:)
    log("token_edit", task_type: task_type, goal: goal, details: { token: token, from: from, to: to })
  end

  private

  def row_for(task_type, widget_id)
    @visitor.widget_feedbacks.find_or_initialize_by(task_type: task_type, widget_id: widget_id)
  end

  def log(kind, task_type:, widget_id: nil, goal: nil, details: {})
    @visitor.interactions.create!(kind: kind, task_type: task_type, widget_id: widget_id,
                                  goal_text: goal.to_s.first(IntentSpec::MAX_GOAL_LENGTH).presence, details: details)
  end
end
