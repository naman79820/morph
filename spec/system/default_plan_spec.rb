require "rails_helper"

# The default plan must describe the dashboard the browser really draws.
# This measures where the CSS grid put each widget and compares it with the
# planner's column, row and spans, at all three viewport classes.
RSpec.describe "Default plan matches the rendered dashboard", type: :system do
  include_context "with demo data"

  # Reads each widget's column, row and spans back from its on-screen box.
  let(:measure_script) do
    <<~JS
    (() => {
      const grid = document.getElementById("dashboard-grid");
      const style = getComputedStyle(grid);
      const gap = parseFloat(style.columnGap);
      const cols = style.gridTemplateColumns.split(" ").length;
      const box = grid.getBoundingClientRect();
      const colWidth = (box.width - gap * (cols - 1)) / cols;
      const rowHeight = parseFloat(style.gridAutoRows);
      return [...grid.querySelectorAll("article.widget:not([hidden])")].map((w) => {
        const r = w.getBoundingClientRect();
        return {
          id: w.dataset.widgetId,
          col: Math.round((r.left - box.left) / (colWidth + gap)) + 1,
          row: Math.round((r.top - box.top) / (rowHeight + gap)) + 1,
          col_span: Math.round((r.width + gap) / (colWidth + gap)),
          row_span: Math.round((r.height + gap) / (rowHeight + gap)),
        };
      });
    })()
    JS
  end

  { desktop: 1440, tablet: 900, phone: 390 }.each do |viewport, width|
    it "places every widget of the overview where the plan says at #{viewport} width" do
      page.driver.browser.manage.window.resize_to(width, 1000)
      visit root_path
      measured = page.evaluate_script(measure_script).map { |w| w.transform_keys(&:to_sym) }

      plan = LayoutPlanner.plan(intent: nil, registry: Widgets.registry, viewport: viewport)
      planned = plan.placements.map { |p| { id: p.widget_id, col: p.col, row: p.row, col_span: p.col_span, row_span: p.row_span } }
      expect(measured).to eq(planned)
      expect(measured.size).to eq(8)
    end
  end
end
