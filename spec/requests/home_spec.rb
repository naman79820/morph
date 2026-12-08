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
    expect(page.css(".hero-scene .scene-cell").size).to eq(20)
  end

  it "shows only what the rules tier and the planner really give: the hero's tokens and the scores" do
    get root_path
    page = Nokogiri::HTML(response.body)
    catalog = EntityCatalog.from_database
    shown = page.css(".token-set").map { |set| set.css(".suggest-token").map { |token| token.text.squish } }
    expect(shown).to eq(HeroScene::GOALS.map { |name| GoalReading.tokens(GoalReading.read(HeroScene.goal_text(name), catalog: catalog)).map { |pair| pair.join(" ") } })
    plan = LayoutPlanner.plan(intent: SampleIntents.fetch("investigate_failures"), registry: Widgets.registry, viewport: :desktop)
    scores = (plan.placements + plan.parked).to_h { |entry| [ Widgets.registry.fetch(entry.widget_id).title, format("%.2f", entry.score) ] }
    expect(page.css(".score-row").map { |row| [ row.at_css(".score-name").text, row.at_css(".score-value").text ] }).to all(satisfy { |title, score| scores[title] == score })
  end

  it "fills each miniature card with its widget's real title and what the widget really shows today" do
    get root_path
    cards = Nokogiri::HTML(response.body).css(".hero-stage .scene-cell").to_h { |cell| [ cell["data-widget-id"], cell ] }
    expect(cards.transform_values { |cell| cell.at_css(".cell-title").text }).to eq(Widgets.registry.declarations.to_h { |d| [ d.id, d.title ] })
    context = DashboardContext.new
    failed = Widgets::KpiFailed.new(context).locals[:failed]
    reasons = Widgets::FailureReasons.new(context).locals[:rows].first(2).pluck(:label)
    expect(cards["kpi_failed"].at_css(".cell-figure").text).to eq(Object.new.extend(FormatHelper).count(failed))
    expect(cards["failure_reasons"].css(".cell-label").map(&:text).first(2)).to eq(reasons)
  end

  it "counts its numbers instead of typing them in, and never links to a bare #" do
    get root_path
    page = Nokogiri::HTML(response.body)
    expect(page.css(".home-number .sr-only").map(&:text)).to eq([ 20, 5, 3, Transaction.count ].map { |n| ActiveSupport::NumberHelper.number_to_delimited(n) })
    expect(page.css("a").map { |a| a["href"] }).to all(satisfy { |href| href.present? && href != "#" && !href.end_with?("/#") })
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

  it "has no timer section, and no link to one, until this visitor makes a run, and never shows another visitor's" do
    get root_path
    page = Nokogiri::HTML(response.body)
    expect([ page.at_css("#your-timer-runs"), page.at_css(".home-links a[href='#your-timer-runs']") ]).to eq([ nil, nil ])

    other = open_session
    record_run(session: other, clicks: 99)
    get root_path
    expect(Nokogiri::HTML(response.body).at_css("#your-timer-runs")).to be_nil

    record_run(clicks: 7)
    get root_path
    page = Nokogiri::HTML(response.body)
    runs = page.css("#your-timer-runs .timer-runs tbody tr")
    expect([ runs.size, runs.first.text.include?("7"), runs.first.text.include?("99") ]).to eq([ 1, true, false ])
    expect(page.at_css(".home-links a[href='#your-timer-runs']")).to be_present
  end
end
