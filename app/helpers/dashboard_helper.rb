module DashboardHelper
  # The grid's inline style for a plan. A goal workspace sets its column
  # count and gives heading rows their natural height; every other row is
  # one fixed-height unit. The morph controller builds the same string.
  def grid_style(plan)
    return nil unless plan.intent

    # In a stepped flow only the first step is on screen at first, and its
    # heading is always row 1.
    heading_rows = plan.flow == :stepped ? [ 1 ] : plan.steps.map(&:row)
    count = plan.flow == :stepped ? plan.steps.first.rows : plan.rows
    rows = (1..count).map { |row| heading_rows.include?(row) ? "auto" : "var(--row-h)" }
    "--columns: #{plan.columns}; grid-template-rows: #{rows.join(' ')};"
  end
end
