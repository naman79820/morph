require "rails_helper"

RSpec.describe "Dashboard in a browser", type: :system do
  include_context "with demo data"

  def horizontal_overflow? = page.evaluate_script("document.documentElement.scrollWidth > window.innerWidth")

  it "shows all 20 widgets at desktop width" do
    visit root_path
    expect(page).to have_css("article.widget", count: 20)
    expect(page).to have_text(/synthetic demo data/i)
    expect(horizontal_overflow?).to be(false)
  end

  it "stacks all 20 widgets in one column at 390px without sideways scrolling" do
    page.driver.browser.manage.window.resize_to(390, 900)
    visit root_path
    expect(page).to have_css("article.widget", count: 20)
    lefts = page.evaluate_script("[...document.querySelectorAll('article.widget')].map(w => Math.round(w.getBoundingClientRect().left))")
    expect(lefts.uniq.size).to eq(1)
    expect(horizontal_overflow?).to be(false)
  end

  it "toggles the theme" do
    visit root_path
    click_button "Theme"
    expect(page).to have_css("html[data-theme='light']")
    click_button "Theme"
    expect(page).to have_css("html[data-theme='dark']")
  end
end
