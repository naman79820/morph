require "rails_helper"

# The home page at /, and links from when the dashboard lived there.
RSpec.describe "Home page", type: :request do
  include_context "with demo data"

  def record_run(session: self, **body)
    run = { mode: "dashboard", clicks: 12, duration_ms: 48_300, bank: "kaveri", method: "upi", viewport: "desktop" }.merge(body)
    session.post "/timer_runs", params: run.to_json, headers: { "CONTENT_TYPE" => "application/json" }
  end

  it "says what Morph does, with a miniature of the 20 widgets, and labels the data" do
    get root_path
    expect(response).to have_http_status(:ok)
    page = Nokogiri::HTML(response.body)
    expect(page.at_css("h1").text.squish).to eq("State your goal. The dashboard rebuilds itself around it.")
    expect(page.at_css(".synthetic-label").text.squish).to start_with("Demo data")
    expect(page.css(".scene-cell").size).to eq(20)
  end

  it "sends goals, typed or suggested, into the dashboard" do
    get root_path
    page = Nokogiri::HTML(response.body)
    expect(page.css(".goal-chips a.chip").map { |a| a["href"] })
      .to eq(SampleIntents::ALL.values.map { |sample| app_path(goal: sample[:goal_text]) })
    expect(page.at_css("form.command-bar")["action"]).to eq(app_path)
  end

  it "sends a shared link from before the dashboard moved on to /app, with its goal" do
    get "/?goal=failed%20UPI%20today"
    expect(response).to have_http_status(:moved_permanently)
    expect(response.location).to end_with("/app?goal=failed+UPI+today")

    get "/?size=compact&utm=x"
    expect(response.location).to end_with("/app?size=compact") # only what the dashboard reads is passed on
  end

  it "shows no timer runs until this visitor makes one, and never another visitor's" do
    get root_path
    expect(Nokogiri::HTML(response.body).at_css("#your-runs").text).to include("You have not timed a task in this browser yet")

    other = open_session
    record_run(session: other, clicks: 99)
    get root_path
    expect(Nokogiri::HTML(response.body).css("#your-runs table")).to be_empty

    record_run(clicks: 7)
    get root_path
    runs = Nokogiri::HTML(response.body).css("#your-runs .timer-runs tbody tr")
    expect(runs.size).to eq(1)
    expect(runs.first.text).to include("7")
    expect(runs.first.text).not_to include("99")
  end
end
