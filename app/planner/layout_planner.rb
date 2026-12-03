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
#              the best widget of every step, then the highest scores, up to
#              the viewport's budget
#   3. SIZE    the best widget in each step is expanded; the rest are
#              standard or compact by score
#   4. PACK    steps in order, each starting on a fresh row; inside a step,
#              first free gap reading left to right, top to bottom
#
# docs/planner.md walks through a worked example.
class LayoutPlanner
  # Grid columns and how many widgets a goal workspace may show.
  VIEWPORTS = {
    desktop: { columns: 12, budget: 10 },
    tablet: { columns: 6, budget: 8 },
    phone: { columns: 1, budget: 6 }
  }.freeze

  # Accepted and carried into the plan today. Task 6 defines what each
  # profile changes (budget, sizes, density, step order).
  PROFILES = %i[default low_vision keyboard_only reduced_motion simplified].freeze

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

  TASK_PHRASES = {
    investigate: "investigating", report: "reporting", resolve: "resolving",
    compare: "comparing", monitor: "monitoring"
  }.freeze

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
  # viewport      :desktop | :tablet | :phone
  # weights       { task_type => { widget_id => 0.5..1.5 } }, learned from feedback
  # pinned        { task_type => [widget_id] }, always placed
  # dismissed     { task_type => [widget_id] }, always parked
  # profile       accessibility profile (see PROFILES)
  # entity_labels { banks: { "kaveri" => "Kaveri Bank" } }, display names for reasons
  def initialize(intent:, registry:, viewport:, weights: {}, pinned: {}, dismissed: {},
                 profile: :default, entity_labels: {})
    @intent = intent
    @registry = registry
    @viewport = viewport.to_sym
    @profile = profile.to_sym
    raise ArgumentError, "unknown viewport #{viewport.inspect}" unless VIEWPORTS.key?(@viewport)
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
    chosen, overflow = select(eligible)
    steps = group_into_steps(chosen)
    steps.each { |_, members| assign_sizes(members) }

    LayoutPlan.new(
      intent: intent, viewport: @viewport, profile: @profile, density: :comfortable, columns: columns,
      steps: steps.map { |key, members| LayoutPlan::Step.new(key: key, title: step_title(key, members), widget_ids: members.map(&:id)) },
      placements: pack(steps) { |c, lead| placed_reason(c, lead) },
      parked: (parked.map { |c| [ c, park_reason(c) ] } + overflow.map { |c| [ c, no_room_reason(c, chosen.size) ] })
                .sort_by { |c, _| c.rank }
                .map { |c, reason| LayoutPlan::Parked.new(widget_id: c.id, score: c.score, reason: reason) }
    )
  end

  private

  attr_reader :intent, :registry

  def columns = VIEWPORTS[@viewport][:columns]
  def budget = VIEWPORTS[@viewport][:budget]
  def task = intent.task_type

  # Picks this task type's entry out of a per-task-type input.
  def for_task(input, default)
    return default if intent.nil?
    input.to_h.transform_keys(&:to_sym).fetch(intent.task_type, default)
  end

  # ---- No intent: the full dashboard ----------------------------------------

  # Every widget at its default size in registry order, packed the same way
  # the browser's grid packs them (grid-auto-flow: dense).
  def default_plan
    members = registry.declarations.each_with_index.map do |declaration, position|
      Candidate.new(declaration: declaration, position: position, score: 0.0, size: declaration.default_size, step: :dashboard)
    end
    steps = { dashboard: members }
    LayoutPlan.new(
      intent: nil, viewport: @viewport, profile: @profile, density: :compact, columns: columns,
      steps: [ LayoutPlan::Step.new(key: :dashboard, title: "Dashboard", widget_ids: members.map(&:id)) ],
      placements: pack(steps) { "Part of the full dashboard" },
      parked: []
    )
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
    "#{candidate.declaration.purpose}. Relevant, but lower priority than the #{shown} shown. Restore it from the dock"
  end

  # The stages for this task type, in order: its own flow if it has one,
  # then every other stage in the general order.
  def stage_order
    listed = STAGE_ORDER.fetch(task, [])
    listed + (GENERAL_ORDER - listed)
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

  # Pinned widgets first, then the best widget of each step (so the flow has
  # no missing step), then the highest scores until the budget is used.
  # Returns [chosen, overflow]. Pins are always kept, even past the budget.
  def select(eligible)
    ranked = eligible.sort_by(&:rank)
    chosen = ranked.select(&:pinned)
    step_leads = step_keys.filter_map { |key| ranked.find { |c| c.step == key } }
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
      else :compact
      end
    end
  end

  # [columns, rows] a widget takes at this viewport. Desktop uses the
  # declared span. Tablet: compact takes half the width, anything else the
  # full width. Phone: full width. Row spans are always as declared.
  def span(candidate)
    declared_cols, rows = candidate.declaration.sizes.fetch(candidate.size)
    cols = case @viewport
    when :desktop then declared_cols
    when :tablet then candidate.size == :compact ? columns / 2 : columns
    else columns
    end
    [ cols, rows ]
  end

  # ---- 4. Pack ----------------------------------------------------------------

  # Places every widget on the grid. Each step starts on a new row, so steps
  # read top to bottom and never interleave. Inside a step a widget takes
  # the first gap it fits, scanning rows top to bottom and columns left to
  # right. The block supplies each placement's reason.
  def pack(steps)
    taken = Set.new # [row, col] cells already used
    next_free_row = 1
    order = 0
    steps.flat_map do |key, members|
      step_start = next_free_row
      members.each_with_index.map do |c, index|
        cols, rows = span(c)
        col, row = first_fit(taken, cols, rows, step_start)
        rows.times { |r| cols.times { |k| taken << [ row + r, col + k ] } }
        next_free_row = [ next_free_row, row + rows ].max
        order += 1
        LayoutPlan::Placement.new(widget_id: c.id, size: c.size, col: col, row: row, col_span: cols, row_span: rows,
                                  order: order, step: key, score: c.score, reason: yield(c, index.zero?))
      end
    end
  end

  def first_fit(taken, cols, rows, start_row)
    (start_row..).each do |row|
      (1..(columns - cols + 1)).each do |col|
        free = rows.times.all? { |r| cols.times.none? { |k| taken.include?([ row + r, col + k ]) } }
        return [ col, row ] if free
      end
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
    earned << "you have used it less for this kind of task" if candidate.weight < 1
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
