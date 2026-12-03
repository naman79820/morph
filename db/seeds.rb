# Synthetic demo data only: every bank, merchant, customer and payment here is
# invented. The data is reproducible: the generator draws from a fixed random
# seed, so the same DEMO_DAY always produces identical rows.
#
#   bin/rails db:seed                      # demo day = today (IST)
#   DEMO_DAY=2026-12-05 bin/rails db:seed  # pin the demo day
#
# Seeding replaces all existing demo data.
summary = DemoData::Generator.new.run!

puts "Seeded synthetic demo data for #{summary[:demo_day]}:"
summary.except(:demo_day).each { |table, count| puts format("  %-13s %6d", table, count) }
