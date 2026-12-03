require "capybara/rspec"

Capybara.default_max_wait_time = 6
# Icon-only buttons (a widget's dismiss button) are found by their aria-label.
Capybara.enable_aria_label = true

RSpec.configure do |config|
  config.before(:each, type: :system) do
    driven_by :selenium, using: :headless_chrome, screen_size: [ 1440, 1000 ] do |options|
      options.add_argument("--no-sandbox")
      options.add_argument("--disable-dev-shm-usage")
    end
    # The browser is shared between examples, so start each one at desktop
    # size with no emulated media left over from the one before.
    page.driver.browser.manage.window.resize_to(1440, 1000)
    page.driver.browser.execute_cdp("Emulation.setEmulatedMedia", features: [])
  end

  # When a browser example fails, say what the page looked like.
  config.after(:each, type: :system) do |example|
    next unless example.exception

    grid = page.first("#dashboard-grid", minimum: 0)
    state = grid ? %w[data-mode data-goal data-viewport data-state].to_h { |name| [ name, grid[name] ] } : "no grid"
    errors = page.driver.browser.logs.get(:browser).map(&:message)
    warn "  page: #{page.current_url} #{state}"
    warn "  console: #{errors.last(5).inspect}"
  end
end

# Helpers for specs that drive the morph in a real browser.
module MorphSystemHelpers
  # Reads every visible widget's column, row and spans back from its
  # on-screen box, using the grid's real track sizes (heading rows are
  # shorter than widget rows, so rows cannot be assumed equal).
  MEASURE_WORKSPACE = <<~JS.freeze
    (() => {
      const grid = document.getElementById("dashboard-grid");
      const style = getComputedStyle(grid);
      const gap = parseFloat(style.columnGap);
      const box = grid.getBoundingClientRect();
      const cols = style.gridTemplateColumns.split(" ").map(parseFloat);
      const rows = style.gridTemplateRows.split(" ").map(parseFloat);
      const starts = (sizes) => { let at = 0; return sizes.map((size) => { const start = at; at += size + gap; return start; }); };
      const colStarts = starts(cols), rowStarts = starts(rows);
      const colEnds = colStarts.map((start, i) => start + cols[i]), rowEnds = rowStarts.map((start, i) => start + rows[i]);
      const nearest = (list, value) => list.reduce((best, v, i) => (Math.abs(v - value) < Math.abs(list[best] - value) ? i : best), 0);
      return [...grid.querySelectorAll("article.widget:not([hidden])")].map((widget) => {
        const r = widget.getBoundingClientRect();
        const col = nearest(colStarts, r.left - box.left), row = nearest(rowStarts, r.top - box.top);
        return {
          id: widget.dataset.widgetId, col: col + 1, row: row + 1,
          col_span: nearest(colEnds, r.right - box.left) - col + 1,
          row_span: nearest(rowEnds, r.bottom - box.top) - row + 1,
        };
      });
    })()
  JS

  def measured_layout
    page.evaluate_script(MEASURE_WORKSPACE).map { |widget| widget.transform_keys(&:to_sym) }
  end

  def planned_layout(plan)
    plan.placements.map { |p| { id: p.widget_id, col: p.col, row: p.row, col_span: p.col_span, row_span: p.row_span } }
  end

  # The plan the server should produce for a sample goal, built the same
  # way the controllers build it.
  def plan_for_goal(name, viewport: :desktop, pinned: [], dismissed: [])
    intent = SampleIntents.fetch(name)
    LayoutPlanner.plan(intent: intent, registry: Widgets.registry, viewport: viewport,
                       pinned: { intent.task_type => pinned }, dismissed: { intent.task_type => dismissed },
                       entity_labels: EntityLabels.lookup(intent.entities).labels)
  end

  # Waits until the morph controller has applied a plan for the goal and
  # finished reloading widget data. Pass "" for the full dashboard.
  def wait_for_goal(name)
    expect(page).to have_css("#dashboard-grid[data-goal='#{name}'][data-state='idle']")
  end

  def choose_goal(name)
    click_link SampleIntents::ALL.fetch(name)[:goal_text]
    wait_for_goal(name)
  end

  def resize_window(width, height = 1000)
    page.driver.browser.manage.window.resize_to(width, height)
  end
end

RSpec.configure { |config| config.include MorphSystemHelpers, type: :system }
