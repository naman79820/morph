# GET /widgets/:id(?intent=<IntentSpec as JSON>): one widget's body as a
# Turbo Frame, loaded for the intent's entities and time range (or the
# dashboard defaults). The morph controller points each placed widget's
# frame here after a move.
class WidgetsController < ApplicationController
  def show
    return head(:not_found) unless Widgets.registry.include?(params[:id])

    intent = params[:intent].present? ? IntentSpec.from_h(JSON.parse(params[:intent])) : nil
    context = intent ? DashboardContext.for_intent(intent) : DashboardContext.new
    # The same controls the plan chose; the browser reorders them anyway when
    # only the task changes, since that does not reload the widget.
    context.controls = ControlPlanner.plan(intent, entity_labels: EntityLabels.lookup(intent.entities).labels) if intent
    widget = Widgets.widget_class(params[:id]).new(context)
    render partial: "widgets/body", locals: { widget: widget, context_key: DashboardContext.key_for(intent) }
  rescue JSON::ParserError, IntentSpec::Invalid, ArgumentError
    head :unprocessable_content
  end
end
