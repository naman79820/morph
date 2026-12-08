# The brief's factors that shaped one plan, in words, for "Why this layout":
# the task and its step order, urgency, screen space, device, the visitor's
# own history, the accessibility profile and density. Each names what it
# changed in this plan, so a judge can see in one click which factor did
# what. It explains; LayoutPlanner decides. Built from the planner's own
# rules and the finished plan, so it cannot drift from what is on screen.
class PlanFactors
  ARROW = " → ".freeze

  def initialize(planner:, intent:, registry:, steps:, placements:, chosen:)
    @planner = planner
    @intent = intent
    @registry = registry
    @steps = steps
    @placements = placements
    @chosen = chosen
  end

  # A goal's workspace: all seven factors.
  def goal
    [ task, urgency, screen, device, history, profile, density ]
  end

  # The overview: no task and no urgency, one plan for every width.
  def overview
    [
      factor(:task, "Task", "None", "None stated: this is the overview",
             "The #{@placements.size} widgets most useful for keeping watch; the rest wait in the widget library"),
      factor(:screen, "Screen", "Any width", "Any width",
             "One plan for every width: the browser reflows the same widgets. A goal is planned for the window's own width"),
      device,
      history,
      profile,
      factor(:density, "Density", "Comfortable", "Comfortable",
             "The overview's density. A goal's workspace is planned tighter (#{name(planner_rule(:density))})")
    ]
  end

  private

  attr_reader :planner

  def task
    order = @steps.map(&:title).join(ARROW)
    effect = "Steps in the task's order: #{order}"
    effect += ". Answer first: the cause comes before the symptom" if planner_rule(:answer_first)
    factor(:task, "Task", LayoutPlanner::TASK_NAMES.fetch(@intent.task_type), LayoutPlanner::TASK_NAMES.fetch(@intent.task_type), effect)
  end

  def urgency
    raised = @chosen.select { |c| c.boost.to_f.positive? }
    effect = if raised.any?
      names = raised.first(3).map { |c| @registry.fetch(c.id).title }
      names << "#{raised.size - 3} more" if raised.size > 3
      "Raised #{count(raised.size, 'widget')} that matter most when it is urgent: #{names.to_sentence}"
    else
      "No widget raised: the goal is not urgent"
    end
    value = LayoutPlanner::URGENCY_NAMES.fetch(@intent.urgency)
    factor(:urgency, "Urgency", value, value, effect)
  end

  def screen
    columns = LayoutPlanner::VIEWPORTS.fetch(planner.viewport)[:columns]
    name = LayoutPlanner::VIEWPORT_NAMES.fetch(planner.viewport)
    factor(:screen, "Screen", name, "#{name}, #{count(columns, 'column')}",
           "Room for up to #{count(planner.budget_now, 'widget')} in #{count(columns, 'column')}: the width the layout has, beside any open panel")
  end

  def device
    value = LayoutPlanner::DEVICE_NAMES.fetch(planner.device)
    touch = planner.device == :touch
    effect = if @intent.nil?
      touch ? "Larger touch targets on every control" : "Standard targets for a mouse"
    elsif planner.stepped_now? && planner.stepped_by_profile?
      "One step at a time, because of the #{LayoutPlanner::PROFILE_NAMES.fetch(planner.profile)} profile"
    elsif planner.stepped_now?
      "One step at a time, with Next and Previous, and larger touch targets"
    elsif planner.viewport == :phone
      "Every step in one scroll: a narrow window used with a mouse is not a phone, so it is not stepped"
    else
      "Every step in one scroll#{', with larger touch targets' if touch}"
    end
    factor(:device, "Device", touch ? "Touch" : "Mouse", value, effect)
  end

  def history
    counts = planner.feedback_counts
    parts = []
    parts << count(counts[:pinned], "pin") if counts[:pinned].positive?
    parts << "#{counts[:dismissed]} hidden" if counts[:dismissed].positive?
    parts << count(counts[:weights], "learned weight") if counts[:weights].positive?
    moved = @placements.select(&:feedback_note)
    effect = if moved.any?
      "Your feedback moved #{titles(moved.map(&:widget_id))}: each card says why"
    elsif parts.any?
      "Your feedback is counted; nothing had to move for it this time"
    else
      "Pin or hide a widget and this plan changes. Pin or bring back three widgets that serve another task and Morph offers to switch"
    end
    short = parts.any? ? parts.join(", ") : "None yet"
    factor(:history, "History", short, short, effect)
  end

  def profile
    name = LayoutPlanner::PROFILE_NAMES.fetch(planner.profile)
    effect = case planner.profile
    when :low_vision then "Fewer, larger widgets (up to #{planner.budget_now}), more space, one step at a time"
    when :simplified then "Answer first, up to #{count(planner.budget_now, 'widget')}, more space, one step at a time"
    when :reduced_motion then "The same plan; widgets cross-fade instead of travelling"
    when :keyboard_only then "The same plan; larger targets and focus rings"
    else "No accessibility change"
    end
    factor(:profile, "Profile", name, name, effect)
  end

  def density
    value = name(planner_rule(:density))
    effect = case planner_rule(:density)
    when :compact then "Tighter than the overview (comfortable), so the whole task fits"
    when :spacious then "More space than the overview (comfortable), for the #{LayoutPlanner::PROFILE_NAMES.fetch(planner.profile)} profile"
    else "The same as the overview"
    end
    factor(:density, "Density", value, value, effect)
  end

  def planner_rule(key) = planner.rule(key)
  def name(symbol) = symbol.to_s.capitalize
  def count(number, noun) = "#{number} #{number == 1 ? noun : noun.pluralize}"
  def titles(ids) = ids.map { |id| @registry.fetch(id).title }.to_sentence

  def factor(key, label, short, value, effect)
    LayoutPlan::Factor.new(key: key, label: label, short: short, value: value, effect: effect)
  end
end
