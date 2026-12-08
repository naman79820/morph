# Turns an intent into a layout. A pure function: the same inputs always give
# the same LayoutPlan, and nothing in here touches the database, the clock or
# a random number.
#
# The planner knows nothing about individual widgets. It reads only their
# declarations from the registry, so there are no per-goal templates: a new
# widget, or a goal nobody scripted, is planned by the same four moves.
#
#   1. SCORE   score = (task fit + 0.3 x entity match + urgency boost) x learned weight
#   2. SELECT  park what is dismissed or irrelevant; keep pinned widgets, then
#              the best widget of each step in the task's own flow, then the
#              highest scores, up to the viewport's budget
#   3. SIZE    the best widget in each step is expanded; the rest are
#              standard or compact by score
#   4. PACK    steps in order, each under its own heading row; inside a step,
#              first free gap reading left to right, top to bottom; then
#              stretch widgets into any leftover gaps so every row is full
#
# The accessibility profile and the viewport adjust these moves (budget,
# smallest size, density, which steps, and whether the goal is shown one
# step at a time). The plan states the flow and the motion; the browser
# only obeys.
#
# Feedback (pins, dismissals, learned weights) arrives as plain inputs. When
# any is present the planner also works out the plan without it, and notes
# on each widget whose place the feedback changed.
#
# docs/planner.md walks through a worked example.
class LayoutPlanner
  # Grid columns per viewport class: how much screen space there is.
  VIEWPORTS = {
    desktop: { columns: 12 },
    tablet: { columns: 6 },
    phone: { columns: 1 }
  }.freeze
  # The space, in words: a desktop window with a panel docked beside the
  # layout has the medium class, so these name the width, not a device.
  VIEWPORT_NAMES = { desktop: "Wide", tablet: "Medium", phone: "Narrow" }.freeze

  # What the visitor is holding, separate from the space: a phone is a
  # narrow screen used by touch; a narrow desktop window is the same space
  # used with a mouse and keyboard. When the browser does not say, a narrow
  # screen is taken to be a phone.
  DEVICES = %i[touch pointer].freeze
  DEVICE_NAMES = { touch: "Touch", pointer: "Mouse and keyboard" }.freeze

  # What each accessibility profile changes in the plan. A profile removes
  # content only when fewer, larger things help that user: low vision and
  # simplified do; keyboard-only and reduced motion keep the default plan
  # and differ in the interface (and in the motion the plan asks for).
  #
  #   budget      how many widgets a goal workspace may show, per viewport
  #   smallest    the smallest size variant a widget may be given
  #   density     how much air a goal's workspace gets (the overview is
  #               always comfortable: a goal packs its steps tighter)
  #   stepped_on  per device, the viewports where the goal is shown one
  #               step at a time
  #   motion      :move (widgets travel) or :none (a cross-fade at most)
  #   answer_first  show only the task's own flow, without the context
  #                 stage, and with the cause before the symptom
  #   overview    how many widgets the dashboard shows when no goal is stated
  EVERY_VIEWPORT = %i[desktop tablet phone].freeze
  DEFAULT_RULES = {
    budget: { desktop: 10, tablet: 8, phone: 6 }, overview: 8, smallest: :compact, density: :compact,
    stepped_on: { touch: %i[phone], pointer: [] }, motion: :move, answer_first: false
  }.freeze
  PROFILE_RULES = {
    default: DEFAULT_RULES,
    keyboard_only: DEFAULT_RULES,
    reduced_motion: DEFAULT_RULES.merge(motion: :none),
    low_vision: DEFAULT_RULES.merge(budget: { desktop: 6, tablet: 5, phone: 4 }, overview: 6, smallest: :standard,
                                    density: :spacious, stepped_on: { touch: EVERY_VIEWPORT, pointer: EVERY_VIEWPORT }),
    simplified: DEFAULT_RULES.merge(budget: { desktop: 5, tablet: 4, phone: 3 }, overview: 6, smallest: :standard,
                                    density: :spacious, stepped_on: { touch: EVERY_VIEWPORT, pointer: EVERY_VIEWPORT },
                                    motion: :none, answer_first: true)
  }.freeze
  PROFILES = PROFILE_RULES.keys.freeze
  OVERVIEW_DENSITY = :comfortable

  PROFILE_NAMES = { default: "Default", keyboard_only: "Keyboard only", reduced_motion: "Reduced motion",
                    low_vision: "Low vision", simplified: "Simplified" }.freeze
  TASK_NAMES = { investigate: "Investigate", report: "Report", resolve: "Resolve", compare: "Compare", monitor: "Monitor" }.freeze
  URGENCY_NAMES = { low: "Low", normal: "Normal", high: "High" }.freeze

  # With no goal stated, the dashboard is planned as a watch over the day:
  # widgets are ranked by how well they serve this task type.
  OVERVIEW_TASK = :monitor

  ENTITY_WEIGHT = 0.3        # how much naming a bank or merchant counts
  RELEVANCE_THRESHOLD = 0.5  # below this score a widget is parked
  STANDARD_THRESHOLD = 0.7   # at or above this a non-lead widget is standard, else compact
  WEIGHT_RANGE = (0.5..1.5)  # learned weights are clamped to this

  # The order of stages for task types that have a natural flow. This names
  # stages, never widgets. A task type without a row uses GENERAL_ORDER.
  STAGE_ORDER = {
    investigate: %i[symptom cause context action],
    report: %i[summary overview context],
    resolve: %i[action summary context]
  }.freeze
  GENERAL_ORDER = %i[symptom cause context action summary].freeze

  # Step titles. Symptom and summary steps are named after their lead
  # widget instead, because what counts as "the symptom" depends on the goal.
  STEP_TITLES = { cause: "Root cause", context: "Related events", action: "Resolution", overview: "At a glance" }.freeze

  # "for investigations": how a task type reads in a feedback note.
  TASK_NOUNS = {
    investigate: "investigations", report: "reports", resolve: "fixes and refunds",
    compare: "comparisons", monitor: "monitoring"
  }.freeze
  SIZE_RANK = { compact: 0, standard: 1, expanded: 2 }.freeze

  TASK_PHRASES = {
    investigate: "investigating", report: "reporting", resolve: "resolving",
    compare: "comparing", monitor: "monitoring"
  }.freeze

  # One widget's rectangle on the grid while a step is being packed.
  Box = Struct.new(:candidate, :col, :row, :cols, :rows)

  # One widget while it is being planned.
  Candidate = Struct.new(:declaration, :position, :fit, :match, :boost, :weight, :score,
                         :pinned, :step, :size, keyword_init: true) do
    def id = declaration.id
    # Sort key: highest score first; ties go to the earlier registry position.
    def rank = [ -score, position ]
  end

  def self.plan(**inputs) = new(**inputs).plan

  # intent        an IntentSpec, or nil for the full dashboard
  # registry      Widgets::Registry (anything with ordered #declarations)
  # viewport      :desktop | :tablet | :phone (screen space)
  # device        :touch | :pointer, or nil to take a phone-sized screen as a phone
  # weights       { task_type => { widget_id => 0.5..1.5 } }, learned from feedback
  # pinned        { task_type => [widget_id] }, always placed
  # dismissed     { task_type => [widget_id] }, always parked
  # profile       accessibility profile (see PROFILES)
  # entity_labels { banks: { "kaveri" => "Kaveri Bank" } }, display names for reasons
  def initialize(intent:, registry:, viewport:, device: nil, weights: {}, pinned: {}, dismissed: {},
                 profile: :default, entity_labels: {})
    @intent = intent
    @registry = registry
    @viewport = viewport.to_sym
    @device = (device || (@viewport == :phone ? :touch : :pointer)).to_sym
    @profile = profile.to_sym
    raise ArgumentError, "unknown viewport #{viewport.inspect}" unless VIEWPORTS.key?(@viewport)
    raise ArgumentError, "unknown device #{device.inspect}" unless DEVICES.include?(@device)
    raise ArgumentError, "unknown profile #{profile.inspect}" unless PROFILES.include?(@profile)

    @weights = for_task(weights, {}).to_h.transform_keys(&:to_s)
    @pinned = Array(for_task(pinned, [])).map(&:to_s)
    # A widget both pinned and dismissed counts as pinned.
    @dismissed = Array(for_task(dismissed, [])).map(&:to_s) - @pinned
    @entity_labels = entity_labels.to_h.transform_keys(&:to_sym)
  end

  def plan
    return default_plan if intent.nil?

    candidates = registry.declarations.each_with_index.map { |declaration, position| score(declaration, position) }
    eligible, parked = candidates.partition { |c| park_reason(c).nil? }
    assign_steps(eligible)
    eligible, left_out = eligible.partition { |c| !left_out?(c) }
    chosen, overflow = select(eligible)
    steps = group_into_steps(chosen)
    steps.each { |_, members| assign_sizes(members) }
    placements, heading_rows, step_rows, rows = pack(steps, headings: true, fill: true, restart: stepped?) { |c, lead| placed_reason(c, lead) }
    parked_entries = (parked.map { |c| [ c, park_reason(c) ] } + left_out.map { |c| [ c, left_out_reason(c) ] } +
                      overflow.map { |c| [ c, no_room_reason(c, chosen.size) ] })
                     .sort_by { |c, _| c.rank }
                     .map { |c, reason| LayoutPlan::Parked.new(widget_id: c.id, score: c.score, reason: reason, parts: parts(c), feedback_note: nil) }
    placements, parked_entries = note_feedback(placements, parked_entries, candidates.index_by(&:id))
    plan_steps = steps.map do |key, members|
      LayoutPlan::Step.new(key: key, title: step_title(key, members), widget_ids: members.map(&:id),
                           row: heading_rows[key], rows: step_rows[key])
    end

    LayoutPlan.new(
      intent: intent, viewport: @viewport, device: @device, profile: @profile, density: rules[:density], columns: columns, rows: rows,
      flow: stepped? ? :stepped : :scroll, motion: rules[:motion],
      steps: plan_steps,
      placements: placements,
      parked: parked_entries,
      controls: ControlPlanner.plan(intent, entity_labels: @entity_labels),
      factors: PlanFactors.new(planner: self, intent: intent, registry: registry, steps: plan_steps, placements: placements,
                               chosen: chosen).goal
    )
  end

  # What PlanFactors reads to explain the plan in the brief's terms.
  attr_reader :viewport, :device, :profile

  def rule(name) = rules.fetch(name)
  def budget_now = budget
  def stepped_now? = stepped?
  # True when the profile alone steps this viewport, whatever the device.
  def stepped_by_profile? = rules[:stepped_on].fetch(:pointer).include?(@viewport)
  def feedback_counts
    { pinned: @pinned.size, dismissed: @dismissed.size, weights: @weights.count { |_, weight| weight.to_f != 1.0 } }
  end
  def overview_size = rules[:overview]

  private

  attr_reader :intent, :registry

  def columns = VIEWPORTS[@viewport][:columns]
  def rules = PROFILE_RULES.fetch(@profile)
  def budget = rules[:budget].fetch(@viewport)
  def stepped? = rules[:stepped_on].fetch(@device).include?(@viewport)
  def task = intent.task_type

  # Picks this task type's entry out of a per-task-type input. With no goal
  # that is the dashboard's own entry.
  def for_task(input, default)
    input.to_h.transform_keys(&:to_sym).fetch(intent ? intent.task_type : Widgets::DASHBOARD, default)
  end

  # ---- No intent: the dashboard -------------------------------------------------

  # A calm overview, not everything at once. The headline tiles lead, then
  # the widgets that serve keeping watch best, until the overview budget is
  # used; the rest are parked in the widget library. A widget the visitor
  # brought back from the library is shown after those, and one they hid is
  # parked; neither changes which widgets make up the overview.
  #
  # Widgets take their dashboard span and are packed the way the browser's
  # grid packs them (grid-auto-flow: dense), with no heading row and no
  # stretching, so the plan describes what the browser really draws.
  def default_plan
    ranked = registry.declarations.each_with_index.map { |declaration, position| overview_candidate(declaration, position) }
                     .sort_by { |c| [ c.declaration.headline? ? 0 : 1, *c.rank ] }
    overview = ranked.first(rules[:overview])
    shown = (overview + (ranked - overview).select(&:pinned)).reject { |c| @dismissed.include?(c.id) }
    placements, _, _, rows = pack({ dashboard: shown }, headings: false, fill: false, restart: false) do |c, _|
      overview_reason(c, overview.include?(c))
    end
    parked = (ranked - shown).map do |c|
      LayoutPlan::Parked.new(widget_id: c.id, score: c.score, reason: overview_park_reason(c), parts: parts(c), feedback_note: nil)
    end
    LayoutPlan.new(
      intent: nil, viewport: @viewport, device: @device, profile: @profile, density: OVERVIEW_DENSITY, columns: columns, rows: rows,
      flow: :scroll, motion: rules[:motion],
      steps: [ LayoutPlan::Step.new(key: :dashboard, title: "Dashboard", widget_ids: shown.map(&:id), row: nil, rows: rows) ],
      placements: placements,
      parked: parked,
      controls: ControlPlanner.plan(nil),
      factors: PlanFactors.new(planner: self, intent: nil, registry: registry, steps: [], placements: placements,
                               chosen: []).overview
    )
  end

  # A widget on the dashboard: scored by how well it serves keeping watch.
  # No entities, no urgency and no learned weight apply without a goal.
  def overview_candidate(declaration, position)
    fit = declaration.serves.fetch(OVERVIEW_TASK, 0.0)
    Candidate.new(declaration: declaration, position: position, fit: fit, match: 0.0, boost: 0.0, weight: 1.0,
                  score: fit, pinned: @pinned.include?(declaration.id), size: declaration.default_size, step: :dashboard)
  end

  def overview_reason(candidate, in_overview)
    earned = if !in_overview then "On the overview because you brought it back from the widget library"
    elsif candidate.declaration.headline? then "A headline figure, always on the overview"
    else "On the overview because it is among the most useful for keeping watch"
    end
    "#{candidate.declaration.purpose}. #{earned}"
  end

  def overview_park_reason(candidate)
    why = @dismissed.include?(candidate.id) ? "You moved this to the widget library" : "Hidden to keep the overview calm"
    "#{candidate.declaration.purpose}. #{why}"
  end

  # ---- 1. Score -----------------------------------------------------------------

  def score(declaration, position)
    fit = declaration.serves.fetch(task, 0.0)
    match = entity_match(declaration)
    boost = intent.urgency == :high ? declaration.urgency_boost : 0.0
    weight = @weights.fetch(declaration.id, 1.0).to_f.clamp(WEIGHT_RANGE)
    Candidate.new(
      declaration: declaration, position: position, fit: fit, match: match, boost: boost, weight: weight,
      score: ((fit + (ENTITY_WEIGHT * match) + boost) * weight).round(3),
      pinned: @pinned.include?(declaration.id)
    )
  end

  # The share of the entity kinds named in the goal that this widget can
  # filter by. No entities named: 0 for every widget.
  def entity_match(declaration)
    named = intent.named_entity_kinds
    named.empty? ? 0.0 : (named & declaration.entities).size.to_f / named.size
  end

  # ---- 2. Select --------------------------------------------------------------

  # Why a widget is parked before selection even starts, or nil if it is
  # still in the running. A dismissal always parks; otherwise a pin always keeps.
  def park_reason(candidate)
    purpose = candidate.declaration.purpose
    if @dismissed.include?(candidate.id) then "You dismissed this for this kind of task"
    elsif candidate.pinned then nil
    elsif candidate.fit.zero? then "#{purpose}. Not used for #{TASK_PHRASES[task]}"
    elsif candidate.score < RELEVANCE_THRESHOLD then "#{purpose}. Not needed for #{TASK_PHRASES[task]}"
    end
  end

  def no_room_reason(candidate, shown)
    "#{candidate.declaration.purpose}. Relevant, but lower priority than the #{shown} shown. Bring it back from the widget library"
  end

  # The stages for this task type, in order: its own flow if it has one,
  # then every other stage in the general order.
  def stage_order
    own_flow + (GENERAL_ORDER - own_flow)
  end

  # The task type's own flow. With answer_first (the simplified profile) it
  # loses the context stage and leads with the cause: the answer, then the
  # evidence, then what to do.
  def own_flow
    flow = STAGE_ORDER.fetch(task, [])
    return flow unless rules[:answer_first]

    flow = (flow.presence || GENERAL_ORDER) - [ :context ]
    flow.include?(:cause) ? [ :cause ] + (flow - [ :cause ]) : flow
  end

  # With answer_first, a widget whose step is outside that short flow is
  # left out (unless the visitor pinned it).
  def left_out?(candidate)
    rules[:answer_first] && !candidate.pinned && own_flow.exclude?(candidate.step)
  end

  def left_out_reason(candidate)
    "#{candidate.declaration.purpose}. Left out to keep this view simple"
  end

  # Each widget joins the step named after its stage. Overview widgets (the
  # headline numbers) join the first step that has widgets of its own,
  # unless this task type gives overview a step of its own.
  def assign_steps(eligible)
    order = stage_order
    stages_present = eligible.map { |c| c.declaration.stage }
    first_step = order.find { |stage| stage != :overview && stages_present.include?(stage) } || :overview
    eligible.each do |c|
      stage = c.declaration.stage
      c.step = stage == :overview && !order.include?(:overview) ? first_step : stage
    end
  end

  # Pinned widgets first, then the best widget of each step in the task's
  # own flow (so that flow has no missing step), then the highest scores
  # until the budget is used. Steps outside the task's flow, and every step
  # of a task type with no flow of its own, have to earn their place on score.
  # Returns [chosen, overflow]. Pins are always kept, even past the budget.
  def select(eligible)
    ranked = eligible.sort_by(&:rank)
    chosen = ranked.select(&:pinned)
    step_leads = own_flow.filter_map { |key| ranked.find { |c| c.step == key } }
    (step_leads + ranked).each do |c|
      chosen << c if chosen.size < budget && !chosen.include?(c)
    end
    [ chosen, ranked - chosen ]
  end

  def step_keys = (stage_order + [ :overview ]).uniq

  # { step key => widgets, best first }, steps in flow order, empty steps dropped.
  def group_into_steps(chosen)
    step_keys.filter_map do |key|
      members = chosen.select { |c| c.step == key }.sort_by(&:rank)
      [ key, members ] if members.any?
    end.to_h
  end

  def step_title(key, members)
    STEP_TITLES.fetch(key) { members.first.declaration.title }
  end

  # ---- 3. Size ----------------------------------------------------------------

  # members is one step's widgets, best first.
  def assign_sizes(members)
    members.each_with_index do |c, index|
      c.size = if index.zero? then :expanded
      elsif c.score >= STANDARD_THRESHOLD then :standard
      else rules[:smallest] # compact, or standard for profiles that need larger things
      end
    end
  end

  # [columns, rows] a widget takes at this viewport. Desktop uses the
  # declared span. Tablet: compact takes half the width, anything else the
  # full width. Phone: full width. Row spans are always as declared.
  def span(candidate)
    declared_cols, rows = intent ? candidate.declaration.sizes.fetch(candidate.size) : candidate.declaration.dashboard_span
    cols = case @viewport
    when :desktop then declared_cols
    when :tablet then candidate.size == :compact ? columns / 2 : columns
    else columns
    end
    [ cols, rows ]
  end

  # ---- 4. Pack ----------------------------------------------------------------

  # Places every widget on the grid, step by step down the page. With
  # headings, each step first takes one full-width row for its heading.
  # With restart (a stepped flow, where only one step is on screen) every
  # step's rows start again at 1.
  # Returns [placements, { step => heading row }, { step => rows it uses }, rows the grid needs].
  # The block supplies each placement's reason.
  def pack(steps, headings:, fill:, restart:)
    next_row = 1
    order = 0
    heading_rows = {}
    step_rows = {}
    placements = steps.flat_map do |key, members|
      next_row = 1 if restart
      first_row = next_row
      if headings
        heading_rows[key] = next_row
        next_row += 1
      end
      boxes = first_fit(members, next_row)
      fill_rows(boxes, next_row) if fill
      next_row = boxes.map { |box| box.row + box.rows }.max
      step_rows[key] = next_row - first_row
      boxes.each_with_index.map do |box, index|
        order += 1
        LayoutPlan::Placement.new(
          widget_id: box.candidate.id, size: box.candidate.size, col: box.col, row: box.row,
          col_span: box.cols, row_span: box.rows, order: order, step: key,
          score: box.candidate.score, reason: yield(box.candidate, index.zero?),
          parts: parts(box.candidate), pinned: box.candidate.pinned == true, feedback_note: nil
        )
      end
    end
    [ placements, heading_rows, step_rows, restart ? step_rows.values.max.to_i : next_row - 1 ]
  end

  # First fit: each widget, best first, takes the first gap it fits,
  # scanning rows top to bottom and columns left to right. This is the same
  # rule the browser's grid uses for auto-placement (grid-auto-flow: dense).
  def first_fit(members, first_row)
    members.each_with_object([]) do |candidate, boxes|
      cols, rows = span(candidate)
      col, row = first_gap(boxes, cols, rows, first_row)
      boxes << Box.new(candidate, col, row, cols, rows)
    end
  end

  def first_gap(boxes, cols, rows, first_row)
    (first_row..).each do |row|
      (1..(columns - cols + 1)).each do |col|
        return [ col, row ] if free?(boxes, col, row, cols, rows)
      end
    end
  end

  # True when the cols x rows rectangle at (col, row) touches no box.
  def free?(boxes, col, row, cols, rows)
    boxes.none? do |box|
      box.col < col + cols && col < box.col + box.cols && box.row < row + rows && row < box.row + box.rows
    end
  end

  # Row fill: first fit leaves gaps when spans do not add up to the grid
  # width. Stretch widgets into them so no row of the step has an empty
  # column: every widget, best first, grows right then left as far as it
  # can; then every widget grows down then up, never past the step's own
  # rows. Repeat until nothing moves. Widgets only grow, in a fixed order,
  # so the result is deterministic.
  def fill_rows(boxes, first_row)
    last_row = boxes.map { |box| box.row + box.rows - 1 }.max
    loop do
      grew = false
      boxes.each do |box|
        while box.col + box.cols <= columns && free?(boxes, box.col + box.cols, box.row, 1, box.rows)
          box.cols += 1
          grew = true
        end
        while box.col > 1 && free?(boxes, box.col - 1, box.row, 1, box.rows)
          box.col -= 1
          box.cols += 1
          grew = true
        end
      end
      boxes.each do |box|
        while box.row + box.rows <= last_row && free?(boxes, box.col, box.row + box.rows, box.cols, 1)
          box.rows += 1
          grew = true
        end
        while box.row > first_row && free?(boxes, box.col, box.row - 1, box.cols, 1)
          box.row -= 1
          box.rows += 1
          grew = true
        end
      end
      break unless grew
    end
  end

  # ---- Feedback notes -----------------------------------------------------------

  def feedback?
    @pinned.any? || @dismissed.any? || @weights.any? { |_, weight| weight.to_f != 1.0 }
  end

  # The score split into the formula's parts, for the inspector.
  # nil on the full dashboard, which is not scored.
  def parts(candidate)
    return nil if candidate.fit.nil?
    { fit: candidate.fit, entity_match: candidate.match.round(3), urgency_boost: candidate.boost, weight: candidate.weight }
  end

  # Compares this plan with the plan the same inputs give without any
  # feedback. A widget whose own feedback changed its place gets a note
  # ("Moved up because you pinned it for investigations"), which also
  # leads its reason. Widgets that merely shifted to make room stay quiet,
  # except a widget that lost its place altogether.
  def note_feedback(placements, parked_entries, candidates)
    return [ placements, parked_entries ] unless feedback?

    baseline = self.class.new(intent: intent, registry: registry, viewport: @viewport, device: @device, profile: @profile).plan
    was = baseline.placements.index_by(&:widget_id)
    # Positions among the widgets both plans show, so one widget arriving
    # does not count as every later widget "moving".
    order_before = baseline.placements.map(&:widget_id) & placements.map(&:widget_id)
    order_now = placements.map(&:widget_id) & order_before

    noted = placements.map do |placement|
      with_note(placement, placed_note(placement, candidates[placement.widget_id], was, order_before, order_now))
    end
    parked_noted = parked_entries.map do |entry|
      with_note(entry, was.key?(entry.widget_id) ? parked_note(candidates[entry.widget_id]) : nil)
    end
    [ noted, parked_noted ]
  end

  def with_note(entry, note)
    note ? entry.with(feedback_note: note, reason: "#{note}. #{entry.reason}") : entry
  end

  def placed_note(placement, candidate, was, order_before, order_now)
    cause = feedback_cause(candidate)
    return nil unless cause

    before = was[placement.widget_id]
    return "Brought in because #{cause}" if before.nil?

    moved = order_now.index(placement.widget_id) - order_before.index(placement.widget_id)
    resized = SIZE_RANK[placement.size] - SIZE_RANK[before.size]
    raised = candidate.pinned || candidate.weight > 1
    if raised && (moved.negative? || resized.positive?) then "Moved up because #{cause}"
    elsif !raised && (moved.positive? || resized.negative?) then "Moved down because #{cause}"
    end
  end

  # A widget that would be shown without feedback but is now in the dock.
  # (A dismissed widget already says so in its reason.)
  def parked_note(candidate)
    return nil if @dismissed.include?(candidate.id)
    return "Parked because #{feedback_cause(candidate)}" if candidate.weight < 1

    "Parked to make room for widgets you pinned or found useful for #{TASK_NOUNS[task]}"
  end

  # The visitor's own feedback on this widget, in words, or nil if none.
  def feedback_cause(candidate)
    if candidate.pinned then "you pinned it for #{TASK_NOUNS[task]}"
    elsif candidate.weight > 1 then "you have found it useful for #{TASK_NOUNS[task]}"
    elsif candidate.weight < 1 then "you dismissed it before for #{TASK_NOUNS[task]}"
    end
  end

  # ---- Reasons ----------------------------------------------------------------

  # One readable sentence or two: what the widget shows, then what earned
  # its place, built from the same parts as the score.
  def placed_reason(candidate, lead)
    earned = []
    earned << "you pinned it for this kind of task" if candidate.pinned
    earned << fit_phrase(candidate.fit)
    earned << "filtered to #{entity_phrase(candidate.declaration)}" if candidate.match.positive?
    earned << "raised because the goal is urgent" if candidate.boost.positive?
    earned << "you have found it useful for this kind of task" if candidate.weight > 1
    earned << "you dismissed it before for this kind of task" if candidate.weight < 1
    earned << "the main view for this step" if lead
    sentence = earned.compact.join("; ")
    "#{candidate.declaration.purpose}. #{sentence[0].upcase}#{sentence[1..]}"
  end

  def fit_phrase(fit)
    if fit >= 0.8 then "central to #{TASK_PHRASES[task]}"
    elsif fit >= 0.5 then "useful for #{TASK_PHRASES[task]}"
    elsif fit.positive? then "background for #{TASK_PHRASES[task]}"
    end
  end

  # "Kaveri Bank and UPI, the bank and payment method in your goal"
  def entity_phrase(declaration)
    kinds = intent.named_entity_kinds & declaration.entities
    names = kinds.flat_map { |kind| intent.entities[kind].map { |code| @entity_labels.dig(kind, code) || code } }
    nouns = kinds.map do |kind|
      noun = DashboardContext::ENTITY_NOUNS.fetch(kind)
      intent.entities[kind].size > 1 ? noun.pluralize : noun
    end
    "#{names.to_sentence}, the #{nouns.to_sentence} in your goal"
  end
end
