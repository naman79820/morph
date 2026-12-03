# GET /widgets/:id(?goal=<sample name>): one widget's body as a Turbo Frame,
# loaded for the goal's entities and time range (or the dashboard defaults).
# The morph controller points each placed widget's frame here after a move.
class WidgetsController < ApplicationController
  def show
    return head(:not_found) unless Widgets.registry.include?(params[:id])
    return head(:unprocessable_content) if params[:goal].present? && SampleIntents.names.exclude?(params[:goal])

    goal = params[:goal].presence
    context = goal ? DashboardContext.for_intent(SampleIntents.fetch(goal)) : DashboardContext.new
    widget = Widgets.widget_class(params[:id]).new(context)
    render partial: "widgets/body", locals: { widget: widget, context_key: goal || "dashboard" }
  end
end
