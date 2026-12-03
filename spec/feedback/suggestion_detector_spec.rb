require "rails_helper"

RSpec.describe SuggestionDetector do
  def suggest(actions, current_task: :report)
    action = Struct.new(:kind, :widget_id)
    described_class.suggest(interactions: actions.map { |kind, id| action.new(kind, id) }, registry: Widgets.registry, current_task: current_task)
  end

  it "knows which task each widget serves best" do
    strongest = %w[failed_transactions settlement_summary refund_queue top_merchants alerts].map do |id|
      described_class.strongest_task(Widgets.registry.fetch(id))
    end
    expect(strongest).to eq(%i[investigate report resolve report monitor])
  end

  it "suggests a task once three different widgets that serve it have drawn interest" do
    interest = [ %w[restore failed_transactions], %w[pin failure_reasons] ]
    expect(suggest(interest)).to be_nil
    expect(suggest(interest + [ %w[dwell bank_hour_heatmap] ])).to eq(:investigate)
  end

  it "counts a widget once however often it is touched" do
    expect(suggest([ %w[pin failed_transactions] ] * 5)).to be_nil
  end

  it "ignores actions that do not show interest" do
    expect(suggest([ %w[dismiss failed_transactions], %w[unpin failure_reasons], %w[dismiss bank_hour_heatmap], [ "token_edit", nil ] ])).to be_nil
  end

  it "never suggests the task the visitor is already doing" do
    interest = [ %w[pin failed_transactions], %w[pin failure_reasons], %w[pin bank_hour_heatmap] ]
    expect(suggest(interest, current_task: :investigate)).to be_nil
  end

  it "looks only at the last ten minutes" do
    expect(described_class::WINDOW).to eq(10.minutes)
  end
end
