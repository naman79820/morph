require "rails_helper"

# Row fill can make a widget larger than its declared size. It must use the
# space, not sit in a corner of it.
RSpec.describe "Widgets stretched by row fill", type: :system do
  include_context "with demo data"

  # How much of a widget's body is blank below its last visible element,
  # and how tall its chart is.
  let(:use_of_space_script) do
    <<~JS
    ((id) => {
      const body = document.querySelector(`#widget-${id} .widget-body`).getBoundingClientRect();
      const parts = [...document.querySelectorAll(`#widget-${id} .widget-body > *`)].filter((el) => el.offsetParent !== null);
      const bottom = Math.max(...parts.map((el) => el.getBoundingClientRect().bottom));
      const chart = document.querySelector(`#widget-${id} .widget-body svg`); // not the card's own icons
      return { height: body.height, blank: (body.bottom - bottom) / body.height, chart: chart ? chart.getBoundingClientRect().height : 0 };
    })
    JS
  end

  def use_of_space(id) = page.evaluate_script("#{use_of_space_script}('#{id}')")

  it "fills Failed payments at 4x2 (declared 4x1) with a chart, leaving no large blank area" do
    visit root_path
    choose_goal("investigate_failures")
    placement = plan_for_goal("investigate_failures").placement("kpi_failed")
    expect([ placement.col_span, placement.row_span ]).to eq([ 4, 2 ])

    space = use_of_space("kpi_failed")
    expect(space["height"]).to be > 180
    expect(space["blank"]).to be < 0.1
    expect(space["chart"]).to be > 0.4 * space["height"]
    expect(page).to have_css("#widget-kpi_failed", text: "Top reason")
  end

  it "leaves no placed widget more than a third blank in the flagship workspace" do
    visit root_path
    choose_goal("investigate_failures")
    blank = plan_for_goal("investigate_failures").placements.to_h { |p| [ p.widget_id, use_of_space(p.widget_id)["blank"].round(2) ] }
    expect(blank.select { |_, share| share > 0.34 }).to be_empty
  end
end
