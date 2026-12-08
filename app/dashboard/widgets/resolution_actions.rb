module Widgets
  # The controls a goal calls for, with live counts. Which controls, in what
  # order and why is the plan's choice (ControlPlanner, through
  # DashboardContext#controls); this widget fills each one in from the data
  # and aims it at the bank or merchant the goal names, or else at the one
  # the open alerts point to.
  #
  # Every control is rendered, the ones not chosen hidden, so the browser can
  # show another goal's choice without reloading. Running one is simulated
  # in the browser: nothing is sent and no data changes, and it says so.
  class ResolutionActions < Base
    declare id: "resolution_actions", title: "Resolution actions", stage: :action,
            purpose: "Suggests the next steps your goal calls for, simulated",
            serves: { resolve: 1.0, investigate: 0.6, monitor: 0.3, report: 0.1, compare: 0.1 },
            entities: %i[banks merchants], reads: %i[alerts banks merchants transactions refunds settlements],
            area: :alerts, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 3 ] }, urgency_boost: 0.5

    SLOW_MS = 10_000

    private

    def load(ctx)
      alerts = Alert.where(status: %w[open acknowledged], triggered_at: ..ctx.now).includes(:bank, :merchant).order(:triggered_at).to_a
      chosen = ctx.controls.index_by(&:key)
      order = chosen.keys
      controls = ControlPlanner::KEYS.map do |key|
        { key: key, **describe(key, ctx, alerts), shown: chosen.key?(key), reason: chosen[key]&.reason }
      end
      { controls: controls.sort_by { |c| order.index(c[:key]) || (order.size + ControlPlanner::KEYS.index(c[:key])) },
        offered: order.size, alert_count: alerts.size }
    end

    # Title and detail for one control, with its live count.
    def describe(key, ctx, alerts)
      case key
      when :notify_bank
        bank = target_bank(ctx, alerts)
        { title: "Notify #{bank&.name || 'the bank'} operations desk",
          detail: "#{counted(bank ? ctx.payments.failed.upi.where(bank: bank).count : 0, 'UPI payment')} failed there #{ctx.period}" }
      when :reroute_upi
        { title: "Route UPI around #{target_bank(ctx, alerts)&.short_name || 'the bank'}",
          detail: "Prefer other PSP handles while it is degraded" }
      when :review_refunds
        merchant = target_merchant(ctx, alerts)
        { title: "Review #{merchant&.name || 'merchant'} refunds",
          detail: "#{counted(merchant ? merchant.refunds.unresolved.count : 0, 'refund')} still open" }
      when :track_reversals
        { title: "Track auto-reversals", detail: "#{counted(reversals(ctx).count, 'debited customer')} awaiting reversal" }
      when :review_timeouts
        { title: "Review the UPI timeout budget",
          detail: "#{counted(ctx.payments.upi.where(latency_ms: SLOW_MS..).count, 'UPI payment')} took over 10 s #{ctx.period}" }
      when :export_report
        { title: "Export this view as CSV", detail: "#{counted(ctx.payments.count, 'payment')} #{ctx.period}" }
      when :release_settlements
        { title: "Clear held settlements", detail: "#{counted(Settlement.held.where(business_date: ctx.day - 1).count, 'merchant payout')} on hold" }
      when :watch_metric
        { title: "Watch #{watched(ctx)} success rate", detail: "Alert if it falls below 90% in any half hour" }
      when :page_oncall
        { title: "Page the on-call engineer", detail: "#{counted(alerts.count { |a| a.severity == 'critical' }, 'critical alert')} open" }
      end
    end

    # "1 refund", "17 refunds", with digit grouping.
    def counted(count, noun) = "#{count.to_fs(:delimited)} #{noun.pluralize(count)}"

    # The bank a control is aimed at: the one the goal names, else the bank
    # behind the latest open UPI alert, else the one with most failures.
    def target_bank(ctx, alerts)
      @target_bank ||= Bank.find_by(code: ctx.entities[:banks].to_a.first) ||
                       alerts.reverse.find { |a| a.bank && a.metric.start_with?("upi_") }&.bank ||
                       Bank.find_by(id: ctx.payments.failed.upi.group(:bank_id).count.max_by(&:last)&.first)
    end

    # The merchant: the one the goal names, else the one behind the latest
    # open alert about a merchant, else the one with most open refunds.
    def target_merchant(ctx, alerts)
      @target_merchant ||= Merchant.find_by(code: ctx.entities[:merchants].to_a.first) ||
                           alerts.reverse.find(&:merchant)&.merchant ||
                           Merchant.find_by(id: Refund.unresolved.group(:merchant_id).count.max_by(&:last)&.first)
    end

    def reversals(ctx)
      scope = Refund.auto_reversal.unresolved
      return scope if ctx.entities[:banks].blank?

      scope.joins(:payment).where(transactions: { bank_id: Bank.where(code: ctx.entities[:banks]).select(:id) })
    end

    def watched(ctx)
      bank = Bank.find_by(code: ctx.entities[:banks].to_a.first)
      return bank.short_name if bank
      return EntityLabels::PAYMENT_METHOD_LABELS.fetch(ctx.entities[:payment_methods].first) if ctx.entities[:payment_methods].present?

      "the overall"
    end
  end
end
