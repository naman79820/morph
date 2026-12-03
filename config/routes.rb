Rails.application.routes.draw do
  # Health check for load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  root "dashboard#show"

  # IntentSpec + viewport in, LayoutPlan out.
  post "morph" => "morph#create"

  # One widget's body as a Turbo Frame, for a goal's entities and time range.
  get "widgets/:id" => "widgets#show", as: :widget
end
