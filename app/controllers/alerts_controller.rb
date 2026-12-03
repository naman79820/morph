# POST /alerts/simulate: fires the seeded Kaveri Bank alert again, as a
# demonstration. Nothing is stored; the response carries the alert and the
# intent inferred from it, and the browser decides when to morph (never
# while the user is busy). The control that calls this is labelled as a
# simulation on screen.
class AlertsController < ApplicationController
  rate_limit to: 30, within: 1.minute, store: Rails.cache, by: -> { visitor_id },
             with: -> { render json: { errors: [ "too many requests, try again in a minute" ] }, status: :too_many_requests }

  def simulate
    alert = Alert.critical.where(metric: "upi_success_rate").includes(:bank, :merchant).order(:triggered_at).last
    return render(json: { errors: [ "no seeded alert to simulate" ] }, status: :not_found) unless alert

    intent = AlertIntent.from_alert(alert)
    render json: {
      simulated: true,
      alert: { title: alert.title, severity: alert.severity },
      intent: intent.to_h
    }
  end
end
