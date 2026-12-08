# POST /morph: a goal and a viewport class in, a LayoutPlan out.
#
#   { "goal": "why are UPI payments failing at Kaveri Bank",   <- typed text, or
#     "intent": { "task_type": "investigate", ... },           <- an edited IntentSpec, or neither
#     "viewport": "desktop" | "tablet" | "phone",                <- screen space
#     "device": "touch" | "pointer" (optional; a phone-sized viewport is taken as touch),
#     "profile": "default" (optional),
#     "pinned": ["widget_id"], "dismissed": ["widget_id"] (optional) }
#
# A typed goal goes through the intent engine; the answer's "engine" key
# says which tier understood it. If the goal was not understood at all the
# answer has only "engine" (tier "none" and a message) and no plan.
# An explicit intent is what the browser sends after the user edits a
# token. Neither goal nor intent returns the dashboard's plan: the overview,
# with the other widgets parked in the widget library.
# Invalid input gets a 422 with every problem listed under "errors".
#
# The plan always uses this visitor's stored pins, dismissals and learned
# weights for the intent's task type, or what they brought back and hid on
# the dashboard itself (see FeedbackController). "pinned" and "dismissed" in
# the body are optional extras on top of those.
class MorphController < ApplicationController
  # Planning only reads: it changes nothing on the server, so the endpoint
  # does not need a CSRF token and can be called with curl.
  skip_forgery_protection

  rescue_from ActionDispatch::Http::Parameters::ParseError do
    render_errors([ "request body must be valid JSON" ])
  end

  def create
    body = request.request_parameters
    errors = []
    viewport = choice(body["viewport"], LayoutPlanner::VIEWPORTS.keys, "viewport", errors)
    device = body["device"].nil? ? nil : choice(body["device"], LayoutPlanner::DEVICES, "device", errors)
    # The visitor's stored accessibility profile, unless the request names one.
    profile = choice(body.fetch("profile", visitor_profile.to_s), LayoutPlanner::PROFILES, "profile", errors)
    pinned = widget_ids(body["pinned"], "pinned", errors)
    dismissed = widget_ids(body["dismissed"], "dismissed", errors)
    errors << "goal must be text" unless body["goal"].nil? || body["goal"].is_a?(String)
    return render_errors(errors) if errors.any?

    intent, labels, engine = understand(body, errors)
    return render_errors(errors) if errors.any?
    return render(json: { engine: engine }) if engine && engine[:tier] == :none

    # Feedback is kept per task type; the dashboard (no goal) has its own.
    scope = intent ? intent.task_type : Widgets::DASHBOARD
    stored = planner_feedback(intent&.task_type)
    plan = LayoutPlanner.plan(
      intent: intent, registry: Widgets.registry, viewport: viewport, device: device, profile: profile,
      weights: stored[:weights],
      pinned: { scope => stored[:pinned].fetch(scope, []) | pinned },
      dismissed: { scope => stored[:dismissed].fetch(scope, []) | dismissed },
      entity_labels: labels
    )
    render json: plan.as_json.merge("engine" => engine, "context_key" => DashboardContext.key_for(intent))
  end

  private

  # Returns [intent, entity labels, engine description].
  def understand(body, errors)
    if body["intent"]
      explicit_intent(body["intent"], errors)
    elsif body["goal"].present?
      engine = IntentEngine.new(visitor: visitor_id)
      resolution = engine.resolve(body["goal"])
      [ resolution.intent, resolution.labels, engine_json(resolution, engine.provider) ]
    else
      [ nil, {}, nil ]
    end
  end

  # An IntentSpec sent as JSON: validated strictly, unknown codes are errors.
  def explicit_intent(raw, errors)
    intent = IntentSpec.from_h(raw)
    lookup = EntityLabels.lookup(intent.entities)
    errors.concat(lookup.errors)
    # An intent the system inferred (from an alert, or from recent
    # activity) is labelled as inferred; anything else was edited by hand.
    tier = if intent.source != :inferred then :edited
    elsif intent.goal_text.to_s.start_with?("Alert:") then :inferred_alert
    else :inferred_activity
    end
    described = { tier: tier, label: IntentEngine::TIER_LABELS[tier], cached: false,
                  confidence: intent.confidence, message: nil, unrecognised: [] }
    [ intent, lookup.labels, described ]
  rescue IntentSpec::Invalid => e
    errors.concat(e.errors.map { |message| "intent: #{message}" })
    [ nil, {}, nil ]
  end

  def choice(value, allowed, field, errors)
    return value.to_sym if value.is_a?(String) && allowed.include?(value.to_sym)

    errors << "#{field} must be one of: #{allowed.join(', ')}"
    nil
  end

  def widget_ids(value, field, errors)
    return [] if value.nil?
    return value if value.is_a?(Array) && value.all? { |id| id.is_a?(String) && Widgets.registry.include?(id) }

    errors << "#{field} must be a list of widget ids"
    []
  end

  def render_errors(errors)
    render json: { errors: errors }, status: :unprocessable_content
  end
end
