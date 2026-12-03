require "rails_helper"

RSpec.describe DashboardContext do
  include_context "with demo data"

  let(:day) { DemoDataSupport::DEMO_DAY }
  let(:midnight) { day.in_time_zone }

  def context(preset, **range)
    described_class.new(time_range: { preset: preset, **range })
  end

  it "defaults to the demo day so far" do
    ctx = described_class.new
    expect([ ctx.from, ctx.to, ctx.period ]).to eq([ midnight, Demo.now, "today" ])
  end

  it "maps each time-range preset to a window and a phrase" do
    expect([ context(:yesterday).from, context(:yesterday).to, context(:yesterday).period ]).to eq([ midnight - 1.day, midnight, "yesterday" ])
    expect([ context(:last_hour).from, context(:last_hour).to ]).to eq([ Demo.now - 1.hour, Demo.now ])
    expect([ context(:last_7d).from, context(:last_7d).period ]).to eq([ midnight - 6.days, "in the last 7 days" ])
    custom = context(:custom, from: "2026-12-03T09:00:00+05:30", to: "2026-12-03T12:00:00+05:30")
    expect(custom.to - custom.from).to eq(3.hours)
  end

  it "builds a context from an intent's entities and time range" do
    ctx = described_class.for_intent(SampleIntents.fetch("settlement_report"))
    expect(ctx.preset).to eq(:yesterday)
    expect(described_class.for_intent(SampleIntents.fetch("investigate_kaveri")).entities[:banks]).to eq([ "kaveri" ])
  end

  it "compares with the same window a day earlier, or a whole window earlier for long ranges" do
    expect(described_class.new.comparison).to eq("vs a day earlier")
    expect(context(:last_7d).comparison).to eq("vs the period before")
  end

  it "loads and renders every widget for every preset" do
    view = ApplicationController.new.view_context
    %i[today yesterday last_hour last_7d].each do |preset|
      Widgets.build(context(preset)).each do |widget|
        html = view.render(partial: "widgets/body", locals: { widget: widget, context_key: "spec" })
        expect(html).to include("widget-body-#{widget.id}"), "#{widget.id} with #{preset}"
      end
    end
  end
end
