# Used when the app starts in production (bin/docker-entrypoint).
namespace :demo do
  desc "Seed the synthetic demo data unless it is already there for DEMO_DAY"
  task ensure_seeded: :environment do
    day = ENV["DEMO_DAY"].present? ? Date.parse(ENV["DEMO_DAY"]) : Time.zone.today
    if DemoData::Generator.needed?(day)
      summary = DemoData::Generator.new(day: day).run!
      puts "Seeded synthetic demo data for #{summary[:demo_day]}: #{summary[:transactions]} transactions."
    else
      puts "Synthetic demo data for #{day} is already loaded."
    end
  end
end
