# Measures the rules tier of the intent engine against the fixture of
# phrasings in spec/fixtures/goal_phrasings.yml and prints what it got wrong.
#
#   bin/rails intent:accuracy
#   bin/rails "intent:explain[why is kaveri upi failing]"
namespace :intent do
  desc "Measure rules-tier accuracy on the phrasing fixture"
  task accuracy: :environment do
    require Rails.root.join("spec/support/catalog")
    rows = CatalogSupport.measure_rules
    confident = rows.select { |row| row[:confident] }
    puts "Rules tier: #{rows.count { |row| row[:correct] }} of #{rows.size} phrasings fully correct (task type and entities)."
    puts "Answered by rules alone (confidence >= #{IntentEngine::THRESHOLD}): #{confident.size} of #{rows.size}; " \
         "#{confident.count { |row| row[:correct] }} of those correct."
    puts "\nMissed:"
    rows.reject { |row| row[:correct] }.each do |row|
      puts format("  %-62s conf %.2f  got %s", row[:text].truncate(60), row[:confidence], row[:got] ? row[:got].first : "nothing")
    end
  end

  desc "Show how the engine reads one goal: intent:explain[text]"
  task :explain, [ :text ] => :environment do |_, args|
    engine = IntentEngine.new
    resolution = engine.resolve(args[:text])
    puts "Tier:    #{resolution.tier_label(engine.provider)}"
    puts "Intent:  #{resolution.intent ? resolution.intent.to_h.except(:goal_text) : 'none'}"
    puts "Message: #{resolution.message}" if resolution.message
  end
end
