# POST /morph: an IntentSpec and a viewport class in, a LayoutPlan out.
#
#   { "intent": { "task_type": "investigate", ... } or null,
#     "viewport": "desktop" | "tablet" | "phone",
#     "profile": "default" (optional),
#     "pinned": ["widget_id"], "dismissed": ["widget_id"] (optional) }
#
# pinned and dismissed apply to the intent's task type. The browser holds
# them in memory for now; the feedback task stores them per visitor.
#
# A null intent returns the full-dashboard plan. Invalid input gets a 422
# with every problem listed under "errors".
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
    profile = choice(body.fetch("profile", "default"), LayoutPlanner::PROFILES, "profile", errors)
    intent = parse_intent(body["intent"], errors)
    pinned = widget_ids(body["pinned"], "pinned", errors)
    dismissed = widget_ids(body["dismissed"], "dismissed", errors)
    lookup = intent ? EntityLabels.lookup(intent.entities) : nil
    errors.concat(lookup.errors) if lookup
    return render_errors(errors) if errors.any?

    task = intent&.task_type
    render json: LayoutPlanner.plan(
      intent: intent, registry: Widgets.registry, viewport: viewport, profile: profile,
      pinned: task ? { task => pinned } : {}, dismissed: task ? { task => dismissed } : {},
      entity_labels: lookup ? lookup.labels : {}
    )
  end

  private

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

  def parse_intent(raw, errors)
    raw.nil? ? nil : IntentSpec.from_h(raw)
  rescue IntentSpec::Invalid => e
    errors.concat(e.errors.map { |message| "intent: #{message}" })
    nil
  end

  def render_errors(errors)
    render json: { errors: errors }, status: :unprocessable_content
  end
end
