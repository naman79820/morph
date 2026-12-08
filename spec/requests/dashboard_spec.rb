require "rails_helper"

RSpec.describe "Dashboard", type: :request do
  context "with seeded demo data" do
    include_context "with demo data"

    it "server-renders the calm overview, with the other widgets parked in the widget library" do
      get root_path
      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      plan = LayoutPlanner.plan(intent: nil, registry: Widgets.registry, viewport: :desktop)
      widgets = page.css("#dashboard-grid > article.widget")
      expect(widgets.size).to eq(20)
      shown = widgets.reject { |w| w["hidden"] }
      expect(shown.map { |w| w["id"] }).to eq(plan.placements.map { |p| "widget-#{p.widget_id}" })
      expect(shown.map { |w| w["data-size"] }).to all(be_in(%w[compact standard expanded]))
      expect(shown.map { |w| w["style"] }).to all(include("view-transition-name: widget-"))
    end

    it "lists every parked widget in the widget library, with the total" do
      get root_path
      page = Nokogiri::HTML(response.body)
      plan = LayoutPlanner.plan(intent: nil, registry: Widgets.registry, viewport: :desktop)
      chips = page.css("#widget-library .dock-chip").map { |chip| chip["data-widget-id"] }
      expect(chips).to match_array(plan.parked.map(&:widget_id))
      expect(page.at_css("#widget-library .library-total").text).to eq("12")
    end

    it "groups the widget library by area, with a count per group" do
      get root_path
      groups = Nokogiri::HTML(response.body).css("#widget-library .library-group")
      expect(groups.map { |g| g["aria-label"] }).to eq([ "Payments, 3 widgets", "Banks, 1 widget", "Alerts and actions, 2 widgets",
                                                          "Merchants, 4 widgets", "Settlements, 2 widgets" ])
    end

    it "labels the data as synthetic and names the pinned demo day" do
      get root_path
      page = Nokogiri::HTML(response.body)
      expect(page.at_css(".synthetic-label").text.squish).to eq("Demo data: synthetic, every bank, merchant and payment is invented")
      expect(page.at_css(".page-date").text).to eq("Thu 3 Dec 2026 · data to #{format('%02d:00', Demo::CUTOFF_HOUR)} IST")
    end

    # The ?size= preview shows every widget, at one size.
    %w[compact standard expanded].each do |size|
      it "renders every widget at the #{size} size" do
        get root_path(size: size)
        sizes = Nokogiri::HTML(response.body).css("article.widget").map { |w| w["data-size"] }
        expect(sizes).to eq([ size ] * 20)
      end
    end
  end

  it "explains how to seed when there is no data" do
    get root_path
    expect(response.body).to include("No demo data yet")
  end
end
