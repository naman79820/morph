# Prints a layout plan as a table, to eyeball what the planner decides.
#
#   bin/rails planner:samples
#   bin/rails "planner:show[investigate_kaveri]"
#   bin/rails "planner:show[settlement_report,phone]"
#   bin/rails "planner:show[none,tablet]"        # the default dashboard plan
namespace :planner do
  desc "List the sample intents"
  task samples: :environment do
    SampleIntents::ALL.each { |name, intent| puts format("%-22s %s", name, intent[:goal_text]) }
    puts format("%-22s %s", "none", "(no intent: the dashboard overview)")
  end

  desc "Print the plan for a sample intent: planner:show[name,viewport]"
  task :show, %i[name viewport] => :environment do |_, args|
    name = args[:name] || "investigate_failures"
    viewport = (args[:viewport] || "desktop").to_sym
    intent = name == "none" ? nil : SampleIntents.fetch(name)
    labels = intent ? EntityLabels.lookup(intent.entities).labels : {}
    registry = Widgets.registry
    plan = LayoutPlanner.plan(intent: intent, registry: registry, viewport: viewport, entity_labels: labels)

    puts "Goal:     #{intent ? intent.goal_text : '(none: the dashboard overview)'}"
    if intent
      named = intent.named_entity_kinds.map { |kind| "#{kind}=#{intent.entities[kind].join(',')}" }
      puts "Intent:   #{intent.task_type}, urgency #{intent.urgency}#{named.any? ? ", #{named.join(' ')}" : ''}"
    end
    puts "Viewport: #{plan.viewport} (#{plan.columns} columns), density #{plan.density}"
    puts "Steps:    #{plan.steps.map.with_index(1) { |step, i| "#{i}. #{step.title}" }.join('  ->  ')}"

    plan.steps.each.with_index(1) do |step, number|
      puts "\n#{number}. #{step.title}  [#{step.key}]"
      puts format("   %-22s %-9s %-9s %-7s %5s  %s", "widget", "size", "col,row", "span", "score", "reason")
      plan.placements.select { |p| p.step == step.key }.each do |p|
        puts format("   %-22s %-9s %-9s %-7s %5.2f  %s", p.widget_id, p.size, "#{p.col},#{p.row}",
                    "#{p.col_span}x#{p.row_span}", p.score, p.reason)
      end
    end

    puts "\nParked (#{plan.parked.size})"
    plan.parked.each { |p| puts format("   %-22s %5.2f  %s", p.widget_id, p.score, p.reason) }
  end
end
