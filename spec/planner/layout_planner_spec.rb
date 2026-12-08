require "rails_helper"

# The planner is pure, so none of these examples touch the database.
RSpec.describe LayoutPlanner do
  let(:registry) { Widgets.registry }
  let(:labels) do
    { banks: { "kaveri" => "Kaveri Bank", "northbridge" => "Northbridge Bank" },
      merchants: { "urban-threads" => "Urban Threads" }, payment_methods: { "upi" => "UPI" } }
  end

  def plan_for(name, viewport: :desktop, **options)
    intent = name && SampleIntents.fetch(name)
    described_class.plan(intent: intent, registry: registry, viewport: viewport, entity_labels: labels, **options)
  end

  def fake_declaration(id: "fx_rates", **overrides)
    Widgets::Declaration.new(
      id: id, title: "FX rates", purpose: "Shows currency conversion rates", stage: :cause,
      serves: { investigate: 1.0 }, reads: %i[transactions], urgency_boost: 0.5, entities: %i[banks],
      sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 8, 3 ] }, **overrides
    )
  end

  describe "the flagship goal" do
    subject(:plan) { plan_for("investigate_failures") }

    it "orders the steps symptom, cause, context, action" do
      expect(plan.steps.map(&:key)).to eq(%i[symptom cause context action])
    end

    it "reads Failed transactions, Root cause, Related events, Resolution" do
      expect(plan.steps.map(&:title)).to eq([ "Failed transactions", "Root cause", "Related events", "Resolution" ])
    end

    it "puts the bank-hour heatmap in the cause step, as its expanded lead" do
      heatmap = plan.placement("bank_hour_heatmap")
      expect(heatmap.step).to eq(:cause)
      expect(heatmap.size).to eq(:expanded)
      expect(plan.step(:cause).widget_ids.first).to eq("bank_hour_heatmap")
    end

    it "parks settlement widgets with a plain reason" do
      parked = plan.parked_entry("settlement_batches")
      expect(parked.reason).to eq("Lists each merchant's payout and any that are held. Not needed for investigating")
    end

    it "stays within the desktop budget and parks the overflow with a way back" do
      expect(plan.placements.size).to eq(10)
      expect(plan.parked.map(&:reason)).to include(a_string_matching(/lower priority than the 10 shown\. Bring it back from the widget library/))
    end
  end

  describe "scoring" do
    it "adds entity match and urgency to task fit" do
      plan = plan_for("investigate_kaveri")
      # fit 1.0 + 0.3 x (bank and method both honoured) + urgency boost 0.4
      expect(plan.placement("bank_hour_heatmap").score).to eq(1.7)
      # fit 0.9 + 0.3 x 1/2 (it filters by bank but not by method) + urgency boost 0.3
      expect(plan.placement("events_feed").score).to eq(1.35)
    end

    it "explains a placement in words a non-engineer can read" do
      reason = plan_for("investigate_kaveri").placement("bank_hour_heatmap").reason
      expect(reason).to eq("Shows the failure rate for each bank in each hour. Central to investigating; " \
                           "filtered to Kaveri Bank and UPI, the bank and payment method in your goal; " \
                           "raised because the goal is urgent; the main view for this step")
    end

    it "always parks a widget whose task fit is 0, whatever its entity match or urgency boost" do
      # The fake serves only investigate, honours banks and has the largest urgency boost.
      intent = IntentSpec.from_h(task_type: "report", urgency: "high", confidence: 1.0, source: "rules",
                                 entities: { banks: [ "kaveri" ] })
      plan = described_class.plan(intent: intent, registry: registry.with(fake_declaration), viewport: :desktop)
      parked = plan.parked_entry("fx_rates")
      expect(parked.score).to eq(0.8) # 0 + 0.3 + 0.5: above the threshold, parked anyway
      expect(parked.reason).to eq("Shows currency conversion rates. Not used for reporting")
    end
  end

  describe "other goals" do
    it "gives the settlement report a different flow from the flagship" do
      report = plan_for("settlement_report")
      expect(report.steps.map(&:key).first(2)).to eq(%i[summary overview])
      expect(report.steps.first.title).to eq("Settlement batch")
      expect(report.placement("settlement_batches").step).to eq(:summary)
      expect(report.placed?("bank_hour_heatmap")).to be(false)
    end

    it "gives the merchant refund goal a different flow again" do
      refunds = plan_for("merchant_refunds")
      expect(refunds.steps.map(&:key).first(2)).to eq(%i[action summary])
      expect(refunds.steps.first.widget_ids.first).to eq("refund_queue")
      expect(refunds.placement("refund_queue").reason).to include("filtered to Urban Threads, the merchant in your goal")
    end

    it "never titles a step Failed transactions unless that widget leads it" do
      refunds = plan_for("merchant_refunds")
      refunds.steps.select { |step| step.title == "Failed transactions" }.each do |step|
        expect(step.widget_ids.first).to eq("failed_transactions")
      end
      refund_step = refunds.steps.find { |step| step.widget_ids.include?("refund_queue") }
      expect(refund_step.title).to eq("Resolution")
    end

    it "lays the three scripted goals out differently" do
      layouts = %w[investigate_failures settlement_report merchant_refunds].map do |name|
        plan_for(name).placements.map { |p| [ p.widget_id, p.size, p.col, p.row ] }
      end
      expect(layouts.uniq.size).to eq(3)
      leads = %w[investigate_failures settlement_report merchant_refunds].map { |name| plan_for(name).placements.first.widget_id }
      expect(leads).to eq(%w[failed_transactions settlement_summary refund_queue])
    end

    it "plans an unscripted goal (compare two banks) from the general stage order" do
      plan = plan_for("compare_banks")
      expect(described_class::STAGE_ORDER).not_to have_key(:compare)
      expect(plan.steps.map(&:key)).to eq(described_class::GENERAL_ORDER & plan.steps.map(&:key))
      expect(plan.steps.size).to be >= 2
    end

    it "fills the unscripted plan with widgets that suit the goal" do
      plan = plan_for("compare_banks")
      expect(plan.placements.map(&:widget_id)).to include("bank_health", "method_failure_rates", "bank_hour_heatmap")
      expect(plan.step(:cause).widget_ids.first).to eq("bank_health")
      expect(plan.placement("bank_health").reason).to include("Kaveri Bank and Northbridge Bank, the banks in your goal")
      expect(plan.placed?("refund_queue")).to be(false)
    end
  end

  describe "determinism" do
    it "returns the same plan for the same input, every time" do
      plans = Array.new(5) { plan_for("investigate_kaveri", viewport: :tablet).as_json }
      expect(plans.uniq.size).to eq(1)
    end

    it "does not depend on the order of entity kinds in the intent" do
      a = IntentSpec.from_h(task_type: "investigate", confidence: 1, source: "rules",
                            entities: { banks: [ "kaveri" ], payment_methods: [ "upi" ] })
      b = IntentSpec.from_h(task_type: "investigate", confidence: 1, source: "rules",
                            entities: { payment_methods: [ "upi" ], banks: [ "kaveri" ] })
      plans = [ a, b ].map { |intent| described_class.plan(intent: intent, registry: registry, viewport: :desktop).placements }
      expect(plans.first).to eq(plans.last)
    end

    it "breaks score ties by registry order" do
      plan = plan_for("investigate_failures")
      tied = plan.placements.select { |p| p.step == :cause && p.score == 1.0 }.map(&:widget_id)
      expect(tied).to eq(registry.ids & tied)
    end
  end

  describe "grid invariants" do
    samples = [ nil ] + SampleIntents.names

    described_class::VIEWPORTS.each do |viewport, settings|
      samples.each do |name|
        context "with #{name || 'no intent'} on #{viewport}" do
          subject(:plan) { plan_for(name, viewport: viewport) }

          it "never overlaps two placements" do
            # In a stepped flow each step has the grid to itself, so rows
            # are only compared within a step.
            cells = plan.placements.flat_map do |p|
              (p.row...(p.row + p.row_span)).to_a.product((p.col...(p.col + p.col_span)).to_a)
                                            .map { |cell| plan.flow == :stepped ? [ p.step, *cell ] : cell }
            end
            expect(cells.uniq.size).to eq(cells.size)
          end

          it "keeps every placement inside the #{settings[:columns]} columns" do
            expect(plan.columns).to eq(settings[:columns])
            expect(plan.placements).to all(satisfy { |p| p.col >= 1 && p.row >= 1 && p.col + p.col_span - 1 <= settings[:columns] })
          end

          it "places or parks every widget exactly once" do
            accounted = plan.placements.map(&:widget_id) + plan.parked.map(&:widget_id)
            expect(accounted).to match_array(registry.ids)
          end

          it "keeps steps in order down the page and lists each widget under its step" do
            first_rows = plan.steps.map { |step| plan.placements.select { |p| p.step == step.key }.map(&:row).min }
            expect(first_rows).to eq(first_rows.sort)
            expect(plan.steps.flat_map(&:widget_ids)).to eq(plan.placements.map(&:widget_id))
          end
        end
      end
    end

    it "shows fewer widgets on smaller viewports" do
      counts = %i[desktop tablet phone].map { |viewport| plan_for("investigate_failures", viewport: viewport).placements.size }
      expect(counts).to eq([ 10, 8, 6 ])
    end

    it "gives a compact widget half the tablet grid (or all of it, to fill a row) and anything else the full width" do
      plan = plan_for("investigate_failures", viewport: :tablet)
      expect(plan.placements.map { |p| [ p.size == :compact, p.col_span ] }.uniq).to all(be_in([ [ true, 3 ], [ true, 6 ], [ false, 6 ] ]))
    end
  end

  describe "step headings" do
    it "gives each step a heading row directly above its widgets" do
      plan = plan_for("investigate_failures")
      expect(plan.steps.first.row).to eq(1)
      plan.steps.each do |step|
        widget_rows = plan.placements.select { |p| p.step == step.key }.map(&:row)
        expect(widget_rows.min).to eq(step.row + 1)
      end
      expect(plan.rows).to eq(plan.placements.map { |p| p.row + p.row_span - 1 }.max)
    end

    it "has no heading row on the full dashboard" do
      expect(plan_for(nil).steps.map(&:row)).to eq([ nil ])
      expect(plan_for(nil).placements.first.row).to eq(1)
    end
  end

  describe "row fill" do
    # Every cell of every step's rows, and how many placements cover it.
    def coverage(plan)
      plan.steps.flat_map do |step|
        members = plan.placements.select { |p| p.step == step.key }
        last_row = members.map { |p| p.row + p.row_span - 1 }.max
        ((step.row + 1)..last_row).to_a.product((1..plan.columns).to_a).map do |row, col|
          members.count { |p| (p.row...(p.row + p.row_span)).cover?(row) && (p.col...(p.col + p.col_span)).cover?(col) }
        end
      end
    end

    it "widens widgets so the flagship's first step has no empty columns" do
      plan = plan_for("investigate_failures")
      first_step = plan.placements.select { |p| p.step == :symptom }
      # Declared spans are 3 and 6 columns; both were stretched to fill their rows.
      expect(first_step.to_h { |p| [ p.widget_id, p.col_span ] }).to include("method_failure_rates" => 8, "volume_timeline" => 12)
      expect(coverage(plan)).to all(eq(1))
    end

    it "never shrinks a widget below its declared span" do
      plan = plan_for("merchant_refunds")
      plan.placements.each do |p|
        cols, rows = registry.fetch(p.widget_id).sizes.fetch(p.size)
        expect([ p.col_span >= cols, p.row_span >= rows ]).to eq([ true, true ]), p.widget_id
      end
    end

    it "leaves no empty cell in any step, for every sample, viewport, single pin and single dismissal" do
      gaps = []
      SampleIntents.names.product(described_class::VIEWPORTS.keys).each do |name, viewport|
        task = SampleIntents.fetch(name).task_type
        variations = [ {} ] + registry.ids.flat_map { |id| [ { pinned: { task => [ id ] } }, { dismissed: { task => [ id ] } } ] }
        variations.each do |options|
          covered = coverage(plan_for(name, viewport: viewport, **options))
          gaps << [ name, viewport, options ] unless covered.all?(1)
        end
      end
      expect(gaps).to be_empty
    end

    it "does not stretch the dashboard, which must match the browser's own placement" do
      plan = plan_for(nil)
      expect(plan.placements.map { |p| [ p.col_span, p.row_span ] })
        .to eq(plan.placements.map { |p| registry.fetch(p.widget_id).dashboard_span })
    end
  end

  describe "which steps are guaranteed a widget" do
    it "keeps the best widget of every step in the task's own flow, even a low-scoring one" do
      plan = plan_for("investigate_failures")
      lead = plan.placement("resolution_actions")
      expect(lead.step).to eq(:action)
      expect(plan.parked.map(&:score).max).to be > lead.score
    end

    it "makes steps outside the flow earn their place: an unscripted goal shows its ten best widgets" do
      plan = plan_for("compare_banks")
      expect(plan.placements.map(&:score).min).to be >= plan.parked.map(&:score).max
    end

    it "does not guarantee a step that the task's flow does not list" do
      plan = plan_for("investigate_failures")
      expect(described_class::STAGE_ORDER[:investigate]).not_to include(:summary)
      expect(plan.steps.map(&:key)).not_to include(:summary)
    end
  end

  describe "the default plan (no intent)" do
    subject(:plan) { plan_for(nil) }

    it "is a calm overview of eight widgets, with the other twelve in the widget library" do
      expect(plan.placements.map(&:widget_id)).to eq(%w[kpi_gmv kpi_success_rate kpi_failed retry_recovery
                                                         volume_timeline alerts bank_health method_failure_rates])
      expect(plan.parked.size).to eq(12)
      expect(plan.parked.map(&:reason)).to all(end_with("Hidden to keep the overview calm"))
      expect(plan.density).to eq(:comfortable)
      expect(plan.steps.map(&:key)).to eq([ :dashboard ])
    end

    it "keeps every widget at its declared dashboard span" do
      plan.placements.each do |p|
        expect([ p.col_span, p.row_span ]).to eq(registry.fetch(p.widget_id).dashboard_span), p.widget_id
      end
    end

    it "fills complete 12-column rows at the top of the dashboard" do
      top = plan.placements.select { |p| p.row == 1 }
      expect(top.sum(&:col_span)).to eq(12)
    end

    it "uses a smaller overview in the low vision and simplified profiles" do
      %i[low_vision simplified].each do |profile|
        expect(plan_for(nil, profile: profile).placements.size).to eq(6), profile
      end
    end

    it "shows a widget brought back from the library after the overview, and parks one moved there" do
      restored = plan_for(nil, pinned: { dashboard: [ "latency_percentiles" ] })
      expect(restored.placements.map(&:widget_id).last).to eq("latency_percentiles")
      expect(restored.placement("latency_percentiles").reason).to end_with("because you brought it back from the widget library")

      hidden = plan_for(nil, dismissed: { dashboard: [ "alerts" ] })
      expect(hidden.placed?("alerts")).to be(false)
      expect(hidden.parked_entry("alerts").reason).to end_with("You moved this to the widget library")
      expect(hidden.placements.size).to eq(7) # nothing is promoted in its place
    end

    it "keeps dashboard feedback apart from every task type's" do
      expect(plan_for(nil, pinned: { investigate: [ "latency_percentiles" ] }).placed?("latency_percentiles")).to be(false)
      expect(plan_for("investigate_failures", dismissed: { dashboard: [ "failed_transactions" ] }).placed?("failed_transactions")).to be(true)
    end

    it "leaves no gap anywhere: every cell of every row is covered exactly once" do
      cells = plan.placements.flat_map do |p|
        (p.row...(p.row + p.row_span)).to_a.product((p.col...(p.col + p.col_span)).to_a)
      end
      expect(cells.uniq.size).to eq(cells.size)
      expect(cells.size).to eq(plan.rows * 12)
    end

    it "opens with the four headline figures, then payments over time as the large card with alerts beside it" do
      first_row = plan.placements.select { |p| p.row == 1 }.map(&:widget_id)
      expect(first_row).to eq(%w[kpi_gmv kpi_success_rate kpi_failed retry_recovery])
      lead = plan.placement("volume_timeline")
      expect([ lead.row, lead.col, lead.col_span, lead.row_span ]).to eq([ 2, 1, 8, 3 ])
      alerts = plan.placement("alerts")
      expect([ alerts.row, alerts.col, alerts.col_span ]).to eq([ 2, 9, 4 ])
    end
  end

  describe "feedback inputs" do
    it "changes the plan when learned weights change" do
      before = plan_for("investigate_failures")
      after = plan_for("investigate_failures", weights: { investigate: { "latency_percentiles" => 1.5, "bank_hour_heatmap" => 0.5 } })

      expect(before.placed?("latency_percentiles")).to be(false)
      expect(after.placement("latency_percentiles").score).to eq(1.2)
      expect(after.step(:cause).widget_ids.first).not_to eq("bank_hour_heatmap")
      expect(after.placements).not_to eq(before.placements)
    end

    it "applies weights only to the task type they were learned for" do
      weights = { report: { "bank_hour_heatmap" => 0.5 } }
      expect(plan_for("investigate_failures", weights: weights).placements).to eq(plan_for("investigate_failures").placements)
    end

    it "clamps learned weights to 0.5..1.5" do
      plan = plan_for("investigate_failures", weights: { investigate: { "bank_hour_heatmap" => 40 } })
      expect(plan.placement("bank_hour_heatmap").score).to eq(1.5)
    end

    it "always places a pinned widget, even one that would otherwise be parked" do
      expect(plan_for("investigate_failures").placed?("settlement_summary")).to be(false)

      plan = plan_for("investigate_failures", pinned: { investigate: [ "settlement_summary" ] })
      expect(plan.placement("settlement_summary").reason).to include("You pinned it for this kind of task")
      expect(plan.placements.size).to eq(10) # the pin counts toward the budget
    end

    it "keeps every pin even when there are more pins than the budget" do
      plan = plan_for("investigate_failures", viewport: :phone, pinned: { investigate: registry.ids.first(8) })
      expect(plan.placements.map(&:widget_id)).to include(*registry.ids.first(8))
    end

    it "always parks a dismissed widget, with the dismissal as the reason" do
      plan = plan_for("investigate_failures", dismissed: { investigate: [ "failed_transactions" ] })
      expect(plan.parked_entry("failed_transactions").reason).to eq("You dismissed this for this kind of task")
      expect(plan.steps.first.title).not_to eq("Failed transactions")
    end

    it "ignores pins and dismissals made for another task type" do
      plan = plan_for("investigate_failures", dismissed: { report: [ "failed_transactions" ] }, pinned: { report: [ "settlement_summary" ] })
      expect(plan.placements).to eq(plan_for("investigate_failures").placements)
    end
  end

  describe "accessibility profiles" do
    def placements(profile, viewport: :desktop, name: "investigate_failures")
      plan_for(name, viewport: viewport, profile: profile).placements.map { |p| [ p.widget_id, p.size, p.col, p.row, p.col_span, p.row_span ] }
    end

    it "keeps exactly the default placements for keyboard-only and reduced motion, on every goal and viewport" do
      SampleIntents.names.product(described_class::VIEWPORTS.keys).each do |name, viewport|
        %i[keyboard_only reduced_motion].each do |profile|
          expect(placements(profile, viewport: viewport, name: name)).to eq(placements(:default, viewport: viewport, name: name)),
                                                                         "#{profile} #{name} #{viewport}"
        end
      end
    end

    it "asks for no motion in the reduced-motion and simplified profiles only" do
      motions = described_class::PROFILES.to_h { |profile| [ profile, plan_for("investigate_failures", profile: profile).motion ] }
      expect(motions).to eq(default: :move, keyboard_only: :move, low_vision: :move, reduced_motion: :none, simplified: :none)
    end

    it "gives low vision a measurably different plan: fewer, larger widgets" do
      default = plan_for("investigate_failures")
      plan = plan_for("investigate_failures", profile: :low_vision)

      expect(placements(:low_vision)).not_to eq(placements(:default))
      expect([ default.placements.size, plan.placements.size ]).to eq([ 10, 6 ])
      expect(plan.placements.map(&:size)).not_to include(:compact)
      expect(%i[desktop tablet phone].map { |v| plan_for("investigate_failures", viewport: v, profile: :low_vision).placements.size }).to eq([ 6, 5, 4 ])
    end

    it "gives low vision more air and one step at a time, through the same steps as default" do
      default = plan_for("investigate_failures")
      plan = plan_for("investigate_failures", profile: :low_vision)

      expect([ plan.density, plan.flow ]).to eq(%i[spacious stepped])
      expect(plan.steps.map(&:key)).to eq(default.steps.map(&:key))
    end

    it "gives simplified a measurably different plan: at most five larger widgets, one step at a time" do
      plan = plan_for("investigate_failures", profile: :simplified)

      expect(placements(:simplified)).not_to eq(placements(:default))
      expect(placements(:simplified)).not_to eq(placements(:low_vision))
      expect(plan.placements.size).to eq(5)
      expect(plan.placements.map(&:size)).not_to include(:compact)
      expect([ plan.density, plan.flow ]).to eq(%i[spacious stepped])
    end

    it "gives simplified the answer first and no context step" do
      plan = plan_for("investigate_failures", profile: :simplified)

      expect(plan_for("investigate_failures").steps.map(&:key)).to eq(%i[symptom cause context action])
      expect(plan.steps.map(&:key)).to eq(%i[cause symptom action])
      expect(plan.steps.map(&:title)).to eq([ "Root cause", "Failed transactions", "Resolution" ])
      expect(plan.parked_entry("events_feed").reason).to eq("Lists deploys, bank notices and config changes in time order. Left out to keep this view simple")
    end

    it "still places a pinned widget that the simplified profile would leave out" do
      plan = plan_for("investigate_failures", profile: :simplified, pinned: { investigate: [ "events_feed" ] })
      expect(plan.placement("events_feed").step).to eq(:context)
      expect(plan.steps.map(&:key)).to eq(%i[cause symptom action context]) # after the simplified flow, not inside it
    end

    it "never uses a smaller budget than the profile's on any viewport, and never leaves gaps" do
      described_class::PROFILES.product(described_class::VIEWPORTS.keys).each do |profile, viewport|
        plan = plan_for("investigate_kaveri", viewport: viewport, profile: profile)
        budget = described_class::PROFILE_RULES[profile][:budget][viewport]
        expect(plan.placements.size).to be <= budget
        expect((plan.placements.map(&:widget_id) + plan.parked.map(&:widget_id)).sort).to eq(registry.ids.sort)
      end
    end
  end

  describe "the stepped flow" do
    it "is stepped on phones and scrolls on wider screens, in the default profile" do
      flows = %i[desktop tablet phone].map { |viewport| plan_for("investigate_failures", viewport: viewport).flow }
      expect(flows).to eq(%i[scroll scroll stepped])
      expect(plan_for(nil, viewport: :phone).flow).to eq(:scroll) # the full dashboard is never stepped
    end

    it "numbers each step's rows from 1, heading first, so one step fills the grid alone" do
      plan = plan_for("investigate_failures", viewport: :phone)
      plan.steps.each do |step|
        members = plan.placements.select { |p| p.step == step.key }
        expect(step.row).to eq(1)
        expect(members.map(&:row).min).to eq(2)
        expect(step.rows).to eq(members.map { |p| p.row + p.row_span - 1 }.max)
      end
      expect(plan.rows).to eq(plan.steps.map(&:rows).max)
    end

    it "puts each step's lead widget first" do
      plan = plan_for("investigate_failures", viewport: :phone)
      plan.steps.each do |step|
        first = plan.placements.select { |p| p.step == step.key }.min_by(&:row)
        expect(first.widget_id).to eq(step.widget_ids.first)
        expect(first.size).to eq(:expanded)
      end
    end

    it "keeps one running row count down the page when the flow scrolls" do
      plan = plan_for("investigate_failures")
      expect(plan.steps.map(&:row)).to eq(plan.steps.map(&:row).sort.uniq)
      expect(plan.steps.sum(&:rows)).to eq(plan.rows)
    end
  end

  describe "score parts and feedback notes" do
    it "breaks every score into the parts of the formula" do
      plan = plan_for("investigate_kaveri", weights: { investigate: { "bank_health" => 1.3, "kpi_failed" => 0.7 } })
      (plan.placements + plan.parked).each do |entry|
        parts = entry.parts
        rebuilt = ((parts[:fit] + (0.3 * parts[:entity_match]) + parts[:urgency_boost]) * parts[:weight]).round(3)
        expect(rebuilt).to eq(entry.score), entry.widget_id
      end
    end

    it "scores the dashboard by how well each widget serves keeping watch, and nothing else" do
      plan = plan_for(nil)
      (plan.placements + plan.parked).each do |entry|
        fit = registry.fetch(entry.widget_id).serves.fetch(:monitor, 0.0)
        expect(entry.parts).to eq(fit: fit, entity_match: 0.0, urgency_boost: 0.0, weight: 1.0)
        expect(entry.feedback_note).to be_nil
      end
      expect(plan.placements.map(&:pinned).uniq).to eq([ false ])
    end

    it "says so when a pin brings a widget in or moves it up" do
      brought = plan_for("investigate_failures", pinned: { investigate: [ "latency_percentiles" ] }).placement("latency_percentiles")
      expect(brought.feedback_note).to eq("Brought in because you pinned it for investigations")
      expect(brought.pinned).to be(true)

      # A real pin also raises the weight by 0.15, which is what lifts it past its neighbour.
      raised = plan_for("investigate_failures", pinned: { investigate: [ "bank_health" ] },
                                                weights: { investigate: { "bank_health" => 1.15 } }).placement("bank_health")
      expect(raised.feedback_note).to eq("Moved up because you pinned it for investigations")

      # A pin that changes nothing visible says nothing.
      same = plan_for("investigate_failures", pinned: { investigate: [ "bank_health" ] }).placement("bank_health")
      expect(same.feedback_note).to be_nil
    end

    it "says so when a learned weight moves a widget up or down" do
      plan = plan_for("investigate_failures", weights: { investigate: { "bank_health" => 1.5, "failure_reasons" => 0.6 } })
      expect(plan.placement("bank_health").feedback_note).to eq("Moved up because you have found it useful for investigations")
      lowered = plan.placement("failure_reasons") || plan.parked_entry("failure_reasons")
      expect(lowered.feedback_note).to match(/\A(Moved down|Parked) because you dismissed it before for investigations\z/)
    end

    it "tells a widget that lost its place to feedback why, and stays quiet about the rest" do
      plan = plan_for("investigate_failures", pinned: { investigate: %w[latency_percentiles merchant_impact] })
      displaced = plan.parked.select(&:feedback_note)
      expect(displaced.map(&:feedback_note).uniq).to eq([ "Parked to make room for widgets you pinned or found useful for investigations" ])
      untouched = plan.placements.reject(&:pinned)
      expect(untouched.map(&:feedback_note).compact).to be_empty
    end

    it "adds no notes when there is no feedback" do
      plan = plan_for("investigate_failures")
      expect((plan.placements + plan.parked).map(&:feedback_note).compact).to be_empty
    end
  end

  describe "extensibility" do
    it "plans a widget registered in a spec with no change to the planner" do
      plan = described_class.plan(intent: SampleIntents.fetch("investigate_kaveri"),
                                  registry: registry.with(fake_declaration), viewport: :desktop, entity_labels: labels)
      fake = plan.placement("fx_rates")
      expect(fake.step).to eq(:cause)
      expect(fake.score).to eq(1.65) # 1.0 + 0.3 x 1/2 + 0.5
      expect(fake.reason).to start_with("Shows currency conversion rates. Central to investigating; filtered to Kaveri Bank")
    end

    it "mentions no widget id in the planner source: there are no hand-written templates" do
      sources = %w[layout_planner.rb layout_plan.rb].map { |file| Rails.root.join("app/planner", file).read }
      registry.ids.each do |id|
        sources.each { |source| expect(source).not_to match(/\b#{Regexp.escape(id)}\b/), "planner source mentions #{id}" }
      end
    end

    it "has no database, clock or randomness in the planner source" do
      source = Rails.root.join("app/planner/layout_planner.rb").read
      expect(source).not_to match(/\b(Time|Date|Random|rand|ActiveRecord|\.where|\.find_by|Demo)\b/)
    end
  end

  describe "inputs" do
    it "rejects an unknown viewport or profile" do
      expect { plan_for("investigate_failures", viewport: :watch) }.to raise_error(ArgumentError, /viewport/)
      expect { plan_for("investigate_failures", profile: :night) }.to raise_error(ArgumentError, /profile/)
    end

    it "carries the accessibility profile into the plan" do
      expect(plan_for("investigate_failures", profile: :low_vision).profile).to eq(:low_vision)
    end
  end
end
