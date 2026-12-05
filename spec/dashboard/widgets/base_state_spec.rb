require "rails_helper"

# Every widget has an empty state and an error state besides its content.
RSpec.describe Widgets::Base, "#state" do
  include_context "with demo data"

  # A window long before the synthetic data begins, for a merchant that
  # does not exist: nothing can match.
  let(:nothing) do
    DashboardContext.new(entities: { merchants: [ "no-such-merchant" ] },
                         time_range: { preset: :custom, from: "2001-01-01T00:00:00+05:30", to: "2001-01-02T00:00:00+05:30" })
  end

  def render_body(widget)
    ApplicationController.render(partial: "widgets/body", locals: { widget: widget, context_key: "test" })
  end

  it "is ready, with content, for every widget on the dashboard" do
    Widgets.classes.each do |klass|
      widget = klass.new(DashboardContext.new)
      expect(widget.state).to eq(:ready), klass.name
      expect(render_body(widget)).to include('data-state="ready"'), klass.name
    end
  end

  it "renders every widget without failing when nothing matches" do
    Widgets.classes.each do |klass|
      widget = klass.new(nothing)
      expect(%i[ready empty]).to include(widget.state), "#{klass.name} was #{widget.state}"
      expect { render_body(widget) }.not_to raise_error, klass.name
    end
  end

  it "shows the empty state, in words, for widgets that count payments" do
    %w[kpi_failed failed_transactions volume_timeline failure_reasons].each do |id|
      widget = Widgets.widget_class(id).new(nothing)
      expect(widget.state).to eq(:empty), id
      html = render_body(widget)
      expect(html).to include("Nothing to show", "No matching data in the chosen period for the merchant in your goal"), id
    end
  end

  it "shows the error state, and logs, when a widget's queries fail" do
    failing = Class.new(Widgets::KpiFailed) do
      def self.declaration = Widgets::KpiFailed.declaration

      private

      def load(_context) = raise(ActiveRecord::StatementInvalid, "boom")
    end
    allow(Rails.logger).to receive(:error)

    widget = failing.new(DashboardContext.new)
    expect(widget.state).to eq(:error)
    html = render_body(widget)
    expect(html).to include("This widget could not load", "Try again", 'data-state="error"')
    expect(Rails.logger).to have_received(:error).with(/kpi_failed.*boom/)
  end

  describe "what counts as content" do
    let(:widget) { Widgets::KpiFailed.new(DashboardContext.new) }

    {
      "zero counts and empty series" => [ { failed: 0, hourly: [ 0, 0 ], rows: [], top: nil }, false ],
      "labels and times alone" => [ { label: "vs a day earlier", now: Time.zone.now }, false ],
      "one non-zero number" => [ { failed: 0, previous: 3 }, true ],
      "a non-zero value inside a series" => [ { hourly: [ 0, 0, 4 ] }, true ]
    }.each do |what, (locals, expected)|
      it "treats #{what} as #{expected ? 'content' : 'empty'}" do
        expect(widget.send(:content?, locals)).to be(expected)
      end
    end
  end
end
