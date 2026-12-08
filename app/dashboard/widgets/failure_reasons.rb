module Widgets
  # Failed payments today grouped by reason, with whose side it is on.
  class FailureReasons < Base
    declare id: "failure_reasons", title: "Failure reasons", stage: :cause,
            purpose: "Shows why payments failed, most common reason first",
            serves: { investigate: 1.0, resolve: 0.6, monitor: 0.6, report: 0.4, compare: 0.5 },
            entities: %i[banks merchants payment_methods failure_reasons], reads: %i[transactions failure_reasons],
            area: :payments,
            sizes: { compact: [ 3, 1 ], standard: [ 3, 2 ], expanded: [ 6, 3 ] }, default_size: :expanded

    private

    def load(ctx)
      rows = ctx.failed_payments.joins(:failure_reason)
                .group("failure_reasons.code", "failure_reasons.label", "failure_reasons.category")
                .order(Arel.sql("COUNT(*) DESC")).count
                .map { |(code, label, category), count| { code: code, label: label, category: category, count: count } }
      { rows: rows, total: rows.sum { |r| r[:count] } }
    end
  end
end
