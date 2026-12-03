require "rails_helper"

RSpec.describe "Dashboard", type: :request do
  context "with seeded demo data" do
    include_context "with demo data"

    it "server-renders all 20 widgets with stable ids and size variants" do
      get root_path
      expect(response).to have_http_status(:ok)
      page = Nokogiri::HTML(response.body)
      widgets = page.css("#dashboard-grid > article.widget")
      expect(widgets.size).to eq(20)
      expect(widgets.map { |w| w["id"] }).to eq(Widgets::ORDER.map { |id| "widget-#{id}" })
      expect(widgets.map { |w| w["data-size"] }).to all(be_in(%w[compact standard expanded]))
      expect(widgets.map { |w| w["style"] }).to all(include("view-transition-name: widget-"))
    end

    it "labels the data as synthetic and names the pinned demo day" do
      get root_path
      expect(response.body).to include("Synthetic demo data")
      expect(response.body).to include("Demo day: 3 Dec 2026, synthetic data")
    end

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
