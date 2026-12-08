require "rails_helper"

RSpec.describe "Dashboard in a browser", type: :system do
  include_context "with demo data"

  def horizontal_overflow? = page.evaluate_script("document.documentElement.scrollWidth > window.innerWidth")

  # Text cut off by its box, or a widget whose content spills past its card.
  def clipped
    page.evaluate_script(<<~JS)
      (() => {
        const shown = (el) => el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && !el.closest(".sr-only, .widget-heading")
        const cut = [...document.querySelectorAll("#dashboard-grid *")].filter((el) => shown(el) && el.children.length === 0 && el.textContent.trim() &&
          el.scrollWidth > el.clientWidth + 1 && ["hidden", "clip"].includes(getComputedStyle(el).overflowX)).map((el) => el.textContent.trim())
        const spilled = [...document.querySelectorAll("article.widget:not([hidden]) .widget-body")].filter((b) => b.scrollHeight > b.clientHeight + 2)
          .map((b) => b.closest(".widget").dataset.widgetId)
        return cut.concat(spilled)
      })()
    JS
  end

  it "shows the calm overview at desktop width, and labels the data" do
    visit root_path
    wait_for_goal("")
    expect(page).to have_css("article.widget", count: 8)
    expect(page).to have_css(".synthetic-label", text: "Demo data")
    expect(horizontal_overflow?).to be(false)
  end

  { [ 1366, 768 ] => "1366x768", [ 1440, 900 ] => "1440x900", [ 390, 844 ] => "390px" }.each do |(width, height), label|
    %w[light dark].each do |theme|
      it "cuts nothing off at #{label} in the #{theme} theme, on the dashboard and in the flagship workspace" do
        resize_window(width, height)
        visit root_path
        page.execute_script("localStorage.setItem('theme', '#{theme}')")
        visit root_path
        wait_for_goal("")
        expect(page).to have_css("html[data-theme='#{theme}']")
        expect(clipped).to eq([]), "dashboard"
        expect(horizontal_overflow?).to be(false)

        choose_goal("investigate_failures")
        expect(clipped).to eq([]), "flagship"
        expect(horizontal_overflow?).to be(false)
      end
    end
  end

  it "stacks the overview in one column at 390px, with the library as a drawer below it" do
    resize_window(390, 900)
    visit root_path
    wait_for_goal("")
    expect(page).to have_css("article.widget", count: 8)
    lefts = page.evaluate_script("[...document.querySelectorAll('article.widget:not([hidden])')].map(w => Math.round(w.getBoundingClientRect().left))")
    expect(lefts.uniq.size).to eq(1)
    expect(page).to have_css(".library-phone-slot #widget-library")
    expect(horizontal_overflow?).to be(false)
  end

  it "starts light, and the theme control steps through light, dark and the system setting, naming the current one" do
    visit root_path
    expect(page).to have_css("html[data-theme='light']")
    expect(page).to have_button("Theme: Light")
    click_button "Theme"
    expect(page).to have_css("html[data-theme='dark']")
    expect(page).to have_button("Theme: Dark")
    click_button "Theme"
    expect(page).to have_css("html:not([data-theme])")
    expect(page).to have_button("Theme: System")
    expect(page.evaluate_script("localStorage.getItem('theme')")).to eq("system")
    click_button "Theme"
    expect(page).to have_css("html[data-theme='light']")
  end

  it "raises the cards from the canvas in the dark theme" do
    visit root_path
    page.execute_script("document.documentElement.dataset.theme = 'dark'")
    colours = page.evaluate_script("[getComputedStyle(document.body).backgroundColor, getComputedStyle(document.querySelector('article.widget')).backgroundColor]")
    expect(colours.uniq.size).to eq(2)
  end
end
