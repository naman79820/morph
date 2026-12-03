require "rails_helper"

# Measures the rules tier on a fixture of varied phrasings and prints the
# figure. The fixture is a measuring stick, not a target: do not edit its
# labels to raise the number.
RSpec.describe "Rules tier accuracy on the phrasing fixture" do
  let(:rows) { CatalogSupport.measure_rules }

  it "has at least 40 phrasings, including typos and names that do not exist" do
    texts = rows.pluck(:text)
    expect(rows.size).to be >= 40
    expect(texts).to include("investgate faild payments", "investigate Atlantis Bank failures")
  end

  it "prints the measured accuracy and stays above a floor" do
    correct = rows.count { |row| row[:correct] }
    confident = rows.select { |row| row[:confident] }
    RSpec.configuration.reporter.message(
      "\n  Rules tier accuracy: #{correct} of #{rows.size} phrasings fully correct (task type and entities). " \
      "Rules alone answered #{confident.size} confidently; #{confident.count { |row| row[:correct] }} of those were correct.\n"
    )
    expect(correct.to_f / rows.size).to be >= 0.75
  end

  it "is rarely confidently wrong: at least 9 in 10 confident answers are correct" do
    confident = rows.select { |row| row[:confident] }
    expect(confident.count { |row| row[:correct] }.to_f / confident.size).to be >= 0.9
  end
end
