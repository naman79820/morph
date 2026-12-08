# Feedback from the browser: pins, dismissals, dwell time and token edits.
#
#   POST   /feedback        { feedback_action: pin|unpin|restore|dismiss, task_type:, widget_id:, goal: }
#                           (task_type may be "dashboard" here: no goal on screen)
#                           { feedback_action: token_edit, task_type:, goal:, token:, from:, to: }
#   POST   /feedback/dwell  { task_type:, run:, goal:, widgets: { widget_id: seconds } }
#   DELETE /feedback        "Reset what Morph has learned"
#
# These change stored data, so unlike POST /morph they keep CSRF protection.
# Input is validated and each visitor is rate limited.
class FeedbackController < ApplicationController
  WRITES_PER_MINUTE = 120
  WIDGET_ACTIONS = %w[pin unpin restore dismiss].freeze

  rate_limit to: WRITES_PER_MINUTE, within: 1.minute, store: Rails.cache,
             by: -> { visitor_id }, # the visitor's token, issued on their first request
             with: -> { render json: { errors: [ "too many requests, try again in a minute" ] }, status: :too_many_requests }

  rescue_from ActionDispatch::Http::Parameters::ParseError do
    render_errors([ "request body must be valid JSON" ])
  end

  def create
    body = request.request_parameters
    action = body["feedback_action"]
    # Widgets can also be brought back or hidden on the dashboard itself,
    # where there is no task: that feedback is kept as "dashboard".
    scopes = WIDGET_ACTIONS.include?(action) ? Widgets::FEEDBACK_SCOPES : Widgets::TASK_TYPES
    task = task_type(body, scopes)
    return render_errors([ "task_type must be one of: #{scopes.join(', ')}" ]) unless task

    if WIDGET_ACTIONS.include?(action)
      return render_errors([ "widget_id must be a widget id" ]) unless widget?(body["widget_id"])
      recorder.widget_action(action, task_type: task, widget_id: body["widget_id"], goal: body["goal"])
    elsif action == "token_edit"
      return render_errors([ "token must be text" ]) unless body["token"].is_a?(String)
      recorder.token_edit(task_type: task, goal: body["goal"], token: body["token"].first(40),
                          from: body["from"].to_s.first(200), to: body["to"].to_s.first(200))
    else
      return render_errors([ "feedback_action must be one of: #{(WIDGET_ACTIONS + [ 'token_edit' ]).join(', ')}" ])
    end
    respond_with_suggestion(task)
  end

  def dwell
    body = request.request_parameters
    task = task_type(body)
    widgets = body["widgets"]
    errors = []
    errors << "task_type must be one of: #{Widgets::TASK_TYPES.join(', ')}" unless task
    errors << "run must be a short id" unless body["run"].is_a?(String) && body["run"].match?(/\A[\w-]{8,64}\z/)
    errors << "widgets must map widget ids to seconds" unless widgets.is_a?(Hash) && widgets.all? { |id, s| widget?(id) && s.is_a?(Numeric) }
    return render_errors(errors) if errors.any?

    # Never trust the browser's clock beyond the cap.
    seconds = widgets.transform_values { |s| s.clamp(0, FeedbackRules::DWELL_MAX_SECONDS) }
    recorder.dwell(task_type: task, run: body["run"], seconds_by_widget: seconds, goal: body["goal"])
    respond_with_suggestion(task)
  end

  def destroy
    current_visitor&.forget_feedback!
    head :no_content
  end

  private

  def recorder = FeedbackRecorder.new(current_visitor!)

  # 204 normally. If the visitor's recent actions point at another task,
  # the response names it so the page can offer (never force) a switch.
  def respond_with_suggestion(current_task)
    recent = current_visitor!.interactions.where(created_at: SuggestionDetector::WINDOW.ago..)
    task = SuggestionDetector.suggest(interactions: recent, registry: Widgets.registry, current_task: current_task)
    task ? render(json: { suggestion: { task_type: task } }) : head(:no_content)
  end

  def task_type(body, scopes = Widgets::TASK_TYPES)
    body["task_type"].to_s.presence_in(scopes.map(&:to_s))
  end

  def widget?(id) = id.is_a?(String) && Widgets.registry.include?(id)

  def render_errors(errors)
    render json: { errors: errors }, status: :unprocessable_content
  end
end
