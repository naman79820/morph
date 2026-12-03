class ApplicationController < ActionController::Base
  # Only allow modern browsers supporting webp images, web push, badges, import maps, CSS nesting, and CSS :has.
  allow_browser versions: :modern


  private

  # There is no login. An anonymous, signed cookie tells one browser from
  # another (used for the language-model rate limit, and later for feedback).
  def visitor_id
    cookies.signed[:visitor_id] ||= { value: SecureRandom.uuid, expires: 1.year, httponly: true, same_site: :lax }
    cookies.signed[:visitor_id]
  end

  # What the page and POST /morph say about how a goal was understood.
  def engine_json(resolution, provider)
    {
      tier: resolution.tier, label: resolution.tier_label(provider), cached: resolution.cached,
      confidence: resolution.intent&.confidence, message: resolution.message, unrecognised: resolution.unrecognised
    }
  end
end
