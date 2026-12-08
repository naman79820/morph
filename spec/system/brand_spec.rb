require "rails_helper"

# The Morph logo and wordmark lead home from every page and every width,
# named "Morph home", and nothing on the way puts a # in the address.
RSpec.describe "The Morph logo", type: :system do
  include_context "with demo data"

  let(:pages) { [ root_path, app_path, app_path(goal: "Investigate today's failed transactions") ] }

  [ [ 1440, 900 ], [ 390, 844 ] ].each do |width, height|
    it "links home, named \"Morph home\", from every page at #{width} px" do
      resize_window(width, height)
      pages.each do |path|
        visit path
        brand = find_link("Morph home", href: root_path, visible: true)
        expect(brand).to have_css("svg")
        brand.click
        expect(page).to have_current_path(root_path)
        expect(page.current_url).not_to include("#")
      end
    end
  end

  it "opens the timer from the home page without a # in the address" do
    visit app_path(timer: "open")
    expect(page).to have_css("dialog[open]", wait: 5)
    expect(page.current_url).not_to include("#")
    expect(page).to have_current_path(app_path)
  end

  it "skips to the content without a # in the address" do
    visit app_path
    find("body").send_keys(:tab)
    find(".skip-link").click
    expect(page).to have_css("#main:focus")
    expect(page.current_url).not_to include("#")
  end
end
