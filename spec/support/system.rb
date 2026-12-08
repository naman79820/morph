require "capybara/rspec"
require "axe-rspec"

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
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: false)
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
      return [...grid.querySelectorAll("article.widget:not([hidden]):not([data-off-step])")].map((widget) => {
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

  # Where the plan puts each widget. In a stepped flow only one step is on
  # screen, so this is that step's widgets (the first, unless told otherwise).
  def planned_layout(plan, step: nil)
    step ||= plan.steps.first.key if plan.flow == :stepped
    placements = step ? plan.placements.select { |p| p.step == step } : plan.placements
    placements.map { |p| { id: p.widget_id, col: p.col, row: p.row, col_span: p.col_span, row_span: p.row_span } }
  end

  # The order the widget library lists a plan's parked widgets in: by area,
  # and in the plan's own order within each area.
  def library_order(plan)
    by_area = plan.parked.map(&:widget_id).group_by { |id| Widgets.registry.fetch(id).area }
    Widgets::AREAS.keys.flat_map { |area| by_area.fetch(area, []) }
  end

  # The plan for the dashboard with no goal.
  def overview_plan(viewport: :desktop, profile: :default)
    LayoutPlanner.plan(intent: nil, registry: Widgets.registry, viewport: viewport, profile: profile)
  end

  # The text of a suggested goal, by its sample name.
  def goal_text(name) = SampleIntents::ALL.fetch(name.to_s)[:goal_text]

  # What the intent engine makes of a goal with no language-model key: the
  # same thing the server does in these specs.
  def understood(goal)
    IntentEngine.new(llm: nil).resolve(goal)
  end

  # The plan the server should produce for a goal (a sample name or any
  # text), built the same way the controllers build it. Pass intent: to
  # plan an edited intent instead, and visitor: to include that visitor's
  # stored pins, dismissals and learned weights.
  def plan_for_goal(name, viewport: :desktop, device: nil, intent: nil, visitor: nil, profile: nil)
    resolution = understood(SampleIntents::ALL.key?(name.to_s) ? goal_text(name) : name)
    intent ||= resolution.intent
    stored = visitor ? visitor.feedback_for(intent.task_type) : { weights: {}, pinned: [], dismissed: [] }
    LayoutPlanner.plan(intent: intent, registry: Widgets.registry, viewport: viewport, device: device,
                       profile: profile || visitor&.profile || :default,
                       weights: { intent.task_type => stored[:weights] },
                       pinned: { intent.task_type => stored[:pinned] }, dismissed: { intent.task_type => stored[:dismissed] },
                       entity_labels: EntityLabels.lookup(intent.entities).labels)
  end

  # The visitor driving this browser spec: the one most recently active.
  # (A late dwell report from the previous example's page can create
  # another row a moment after this example starts.)
  def the_visitor = Visitor.order(:updated_at).last

  # Waits until the morph controller has applied a plan for the goal and
  # finished reloading widget data. Takes a sample name or the goal text;
  # pass "" for the full dashboard.
  def wait_for_goal(name)
    text = SampleIntents::ALL.key?(name.to_s) ? goal_text(name) : name
    expect(page).to have_css(%(#dashboard-grid[data-goal="#{text}"][data-state="idle"]))
    # ...and until the arrival effects (tokens and steps appearing in turn,
    # charts being uncovered, figures counting up) have finished.
    expect(page).to have_no_css(".dashboard.is-understood, .widget.is-landing, .widget.is-counting")
  end

  # Clicks a suggested goal.
  def choose_goal(name)
    click_link goal_text(name)
    wait_for_goal(name)
  end

  # Types a goal into the command bar and presses Enter.
  def type_goal(text)
    fill_in "goal-input", with: text
    find("#goal-input").send_keys(:enter)
  end

  def resize_window(width, height = 1000)
    page.driver.browser.manage.window.resize_to(width, height)
  end

  # A phone: a narrow window used by touch, so "(pointer: coarse)" matches.
  # A narrow window alone is a narrow desktop window, which gets its own plan.
  def emulate_phone(width = 390, height = 844)
    resize_window(width, height)
    page.driver.browser.execute_cdp("Emulation.setTouchEmulationEnabled", enabled: true, maxTouchPoints: 5)
  end

  # Chooses an accessibility profile in the header and waits for the new plan.
  # The menu is left closed again, as a visitor would leave it.
  def choose_profile(label)
    find(".profile-summary").click
    within(".profile-menu[open]") { choose label }
    find(".profile-summary").click
    expect(page).to have_css("html[data-profile='#{label.parameterize(separator: '_')}']")
    expect(page).to have_css("#dashboard-grid[data-state='idle']")
  end

  # Waits until the first-visit entrance (the mark assembling, the words
  # and the suggested goals arriving) has finished.
  def wait_for_entrance
    arriving = "document.getAnimations().some((a) => ['rise-in', 'mark-in', 'word-in'].includes(a.animationName) && a.playState === 'running')"
    Timeout.timeout(5) { sleep 0.05 while page.evaluate_script(arriving) }
  end

  def focused(attribute = "id") = page.evaluate_script("document.activeElement.#{attribute}")

  # Presses Tab until focus reaches an element matching the selector, as a
  # keyboard user would. Fails if it is never reached (or focus is trapped).
  def tab_to(selector, limit: 120)
    limit.times do
      page.driver.browser.action.send_keys(:tab).perform
      return true if page.evaluate_script("document.activeElement.matches(#{selector.to_json})")
    end
    raise "Tab never reached #{selector} in #{limit} presses; focus is on #{focused('outerHTML').to_s.first(120)}"
  end

  def press(*keys) = page.driver.browser.action.send_keys(*keys).perform

  def press_with_control(key)
    page.driver.browser.action.key_down(:control).send_keys(key).key_up(:control).perform
    page.driver.browser.action.release_actions # make sure Control is up before anything else is typed
    sleep 0.1
  end
end

RSpec.configure { |config| config.include MorphSystemHelpers, type: :system }
