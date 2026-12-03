Rails.application.routes.draw do
  # Health check for load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  root "dashboard#show"

  # IntentSpec + viewport in, LayoutPlan out.
  post "morph" => "morph#create"
end
