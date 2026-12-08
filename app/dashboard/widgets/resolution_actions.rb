module Widgets
  # Next steps derived from open alerts. Each rule below maps an alert metric
  # to concrete actions with live counts. The buttons are not wired: running
  # an action is simulated in a later task and is labelled as such.
  class ResolutionActions < Base
    declare id: "resolution_actions", title: "Resolution actions", stage: :action,
            purpose: "Suggests next steps from the open monitoring alerts",
            serves: { resolve: 1.0, investigate: 0.6, monitor: 0.3, report: 0.1, compare: 0.1 },
            entities: %i[banks merchants], reads: %i[alerts banks merchants transactions refunds settlements],
            area: :alerts, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 2 ], expanded: [ 6, 3 ] }, urgency_boost: 0.5

    private

    def load(ctx)
      alerts = Alert.where(status: %w[open acknowledged], triggered_at: ..ctx.now).includes(:bank, :merchant).order(:triggered_at)
      actions = alerts.flat_map { |alert| actions_for(alert, ctx) }
      { actions: actions, alert_count: alerts.size }
    end

    def actions_for(alert, ctx)
      case alert.metric
      when "upi_success_rate" then bank_outage_actions(alert, ctx)
      when "upi_p95_latency_ms"
        slow = ctx.payments.upi.where(latency_ms: 10_000..).count
        [ { title: "Review UPI timeout budget", detail: "#{slow} UPI payments took over 10 s #{ctx.period}", alert: alert } ]
      when "refund_requests_today"
        open = alert.merchant.refunds.unresolved.count
        [ { title: "Review #{alert.merchant.name} refunds", detail: "#{open} refunds still open", alert: alert } ]
      when "held_settlements"
        held = Settlement.held.where(business_date: ctx.day - 1).count
        [ { title: "Clear held settlements", detail: "#{held} merchant payouts on hold", alert: alert } ]
      else []
      end
    end

    def bank_outage_actions(alert, ctx)
      bank = alert.bank
      failed = ctx.payments.failed.upi.where(bank: bank).count
      reversals = Refund.auto_reversal.unresolved.joins(:payment).where(transactions: { bank_id: bank.id }).count
      [
        { title: "Notify #{bank.name} operations desk", detail: "#{failed} UPI payments failed at #{bank.short_name} #{ctx.period}", alert: alert },
        { title: "Route UPI around #{bank.short_name}", detail: "Prefer other PSP handles while degraded", alert: alert },
        { title: "Track auto-reversals", detail: "#{reversals} debited customers awaiting reversal", alert: alert }
      ]
    end
  end
end
