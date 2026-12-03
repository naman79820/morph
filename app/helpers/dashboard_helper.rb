module DashboardHelper
  # The grid's inline style for a plan. A goal workspace sets its column
  # count and gives heading rows their natural height; every other row is
  # one fixed-height unit. The morph controller builds the same string.
  def grid_style(plan)
    return nil unless plan.intent

    heading_rows = plan.steps.map(&:row)
    rows = (1..plan.rows).map { |row| heading_rows.include?(row) ? "auto" : "var(--row-h)" }
    "--columns: #{plan.columns}; grid-template-rows: #{rows.join(' ')};"
  end
end
