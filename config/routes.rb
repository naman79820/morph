Rails.application.routes.draw do
  # Health check for load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  root "dashboard#show"

  # IntentSpec + viewport in, LayoutPlan out.
  post "morph" => "morph#create"

  # What the visitor teaches Morph: pins, dismissals, dwell time, token edits.
  post "feedback" => "feedback#create"
  post "feedback/dwell" => "feedback#dwell"
  delete "feedback" => "feedback#destroy"

  # One widget's body as a Turbo Frame, for a goal's entities and time range.
  get "widgets/:id" => "widgets#show", as: :widget
end
