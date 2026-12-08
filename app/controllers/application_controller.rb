class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern


  private

  # There is no login and no personal data. An anonymous, signed cookie
  # holding a random token tells one browser from another.
  def visitor_id
    cookies.signed[:visitor_id] ||= { value: SecureRandom.uuid, expires: 1.year, httponly: true, same_site: :lax }
    cookies.signed[:visitor_id]
  end

  # The stored visitor for this browser, if they have given any feedback yet.
  def current_visitor
    @current_visitor ||= Visitor.find_by(token: visitor_id)
  end

  # The stored visitor, created on their first piece of feedback.
  def current_visitor!
    @current_visitor ||= current_visitor || Visitor.create_or_find_by!(token: visitor_id)
  end

  # This visitor's pins, dismissals and learned weights for a task type, in
  # the shape the layout planner takes. Empty for a visitor with no feedback.
  # With no task type it is what they have done on the dashboard itself:
  # widgets brought back from the widget library, and widgets hidden.
  def planner_feedback(task_type)
    return { weights: {}, pinned: {}, dismissed: {} } unless current_visitor

    scope = task_type || Widgets::DASHBOARD
    stored = current_visitor.feedback_for(scope)
    { weights: { scope => stored[:weights] }, pinned: { scope => stored[:pinned] },
      dismissed: { scope => stored[:dismissed] } }
  end

  # The accessibility profile this visitor chose, or the default.
  def visitor_profile
    (current_visitor&.profile || "default").to_sym
  end
  helper_method :visitor_profile

  # What the page and POST /morph say about how a goal was understood.
  def engine_json(resolution, provider)
    {
      tier: resolution.tier, label: resolution.tier_label(provider), cached: resolution.cached,
      confidence: resolution.intent&.confidence, message: resolution.message, unrecognised: resolution.unrecognised
    }
  end
end
