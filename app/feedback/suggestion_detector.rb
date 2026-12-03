# Notices when a visitor's recent actions point at a different task from the
# workspace they are in, and names that task so the page can OFFER it. It
# never changes the layout itself. Pure: interactions and declarations in.
#
# The rule: in the recent window, the visitor showed interest in at least
# THRESHOLD different widgets (by pinning, restoring, or reading for ten
# seconds or more) whose strongest task type is the same one, and that task
# type is not the current workspace's.
module SuggestionDetector
  THRESHOLD = 3
  WINDOW = 10.minutes
  INTEREST = %w[pin restore dwell].freeze

  module_function

  # interactions: objects with kind and widget_id, already limited to the
  # recent window. Returns a task type symbol, or nil.
  def suggest(interactions:, registry:, current_task:)
    widgets = interactions.select { |interaction| INTEREST.include?(interaction.kind) }.map(&:widget_id).uniq
    tasks = widgets.filter_map { |id| strongest_task(registry.fetch(id)) if registry.include?(id) }
    task, count = tasks.tally.max_by { |candidate, total| [ total, -Widgets::TASK_TYPES.index(candidate) ] }
    task if count.to_i >= THRESHOLD && task != current_task&.to_sym
  end

  # The task type a widget serves best; ties go to the earlier task type.
  def strongest_task(declaration)
    declaration.serves.max_by { |task, affinity| [ affinity, -Widgets::TASK_TYPES.index(task) ] }.first
  end
end
