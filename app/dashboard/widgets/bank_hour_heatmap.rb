module Widgets
  # Failure rate for each issuer bank in each hour of the demo day.
  class BankHourHeatmap < Base
    MIN_SAMPLE = 8 # hours with fewer decided payments are left blank
    declare id: "bank_hour_heatmap", title: "Failures by bank and hour", stage: :cause,
            purpose: "Shows the failure rate for each bank in each hour",
            serves: { investigate: 1.0, compare: 0.8, monitor: 0.6, resolve: 0.3, report: 0.2 },
            entities: %i[banks payment_methods], reads: %i[transactions banks],
            area: :banks, dashboard: [ 6, 3 ],
            sizes: { compact: [ 3, 1 ], standard: [ 5, 2 ], expanded: [ 12, 3 ] }, urgency_boost: 0.4

    private

    def load(ctx)
      counts = ctx.payments.where(status: %w[success failed])
                  .group(:bank_id, Arel.sql(ctx.bucket_sql(3600)), :status).count
      hours = ctx.bucket_count(3600)
      banks = Bank.where(id: counts.keys.map(&:first).uniq).order(:name)
      rows = banks.map do |bank|
        cells = Array.new(hours) do |hour|
          ok = counts[[ bank.id, hour, "success" ]].to_i
          bad = counts[[ bank.id, hour, "failed" ]].to_i
          rate = ok + bad < MIN_SAMPLE ? nil : 100.0 * bad / (ok + bad)
          { value: rate, failed: bad, total: ok + bad, hour: ctx.bucket_start(hour, 3600).hour }
        end
        { bank: bank, cells: cells }
      end
      worst_row = rows.max_by { |r| r[:cells].filter_map { |c| c[:value] }.max.to_f }
      worst_cell = worst_row && worst_row[:cells].compact.max_by { |c| c[:value].to_f }
      { rows: rows, hours: hours, worst_bank: worst_row&.dig(:bank), worst_cell: worst_cell }
    end
  end
end
