module Widgets
  # Deploys, bank status notices, config changes and alerts in time order.
  class EventsFeed < Base
    declare id: "events_feed", title: "Related events", stage: :context,
            purpose: "Lists deploys, bank notices and config changes in time order",
            serves: { investigate: 0.9, resolve: 0.5, monitor: 0.6, report: 0.2, compare: 0.2 },
            entities: %i[banks merchants], reads: %i[events banks],
            area: :alerts, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 4, 3 ], expanded: [ 6, 4 ] }, urgency_boost: 0.3

    private

    def load(ctx)
      scope = Event.where(occurred_at: ..ctx.now).includes(:bank)
      scope = scope.where(bank: Bank.where(code: ctx.entities[:banks])).or(scope.where(bank_id: nil)) if ctx.entities[:banks].present?
      events = scope.order(occurred_at: :desc).limit(14).to_a
      { events: events, today_count: scope.where(occurred_at: ctx.from...ctx.to).count }
    end
  end
end
