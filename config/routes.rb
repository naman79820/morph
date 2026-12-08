Rails.application.routes.draw do
  # Health check for load balancers and uptime monitors.
  get "up" => "rails/health#show", as: :rails_health_check

  # The home page: what Morph is, the layouts in miniature, and this
  # visitor's own task timer results. A shared link from before the dashboard
  # moved (/?goal=…) is redirected to /app with its query intact.
  root "home#show"

  # The dashboard, and a goal's workspace with ?goal=<text>.
  get "app" => "dashboard#show", as: :app

  # IntentSpec + viewport in, LayoutPlan out.
  post "morph" => "morph#create"

  # What the rules tier understands of a goal while it is being typed
  # (the command bar's suggestion list). Never calls the language model.
  get "understand" => "suggestions#show"

  # What the visitor teaches Morph: pins, dismissals, dwell time, token edits.
  post "feedback" => "feedback#create"
  post "feedback/dwell" => "feedback#dwell"
  delete "feedback" => "feedback#destroy"

  # The visitor's accessibility profile.
  patch "profile" => "profiles#update"

  # Fires the seeded alert again, as a labelled simulation.
  post "alerts/simulate" => "alerts#simulate"

  # The task timer: this visitor's recorded runs, and recording one.
  resources :timer_runs, only: %i[index create]

  # One widget's body as a Turbo Frame, for a goal's entities and time range.
  get "widgets/:id" => "widgets#show", as: :widget
end
