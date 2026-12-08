require "rails_helper"

# The command bar's layout, wherever it is (the dashboard, a goal's
# workspace, the home page), at a phone, 1366 by 768 and 1440 by 900, in both
# themes, with the sidebar expanded and collapsed: a long goal typed in
# never runs under the search icon or the Ctrl K hint, the placeholder ends
# in an ellipsis, and the suggestions open directly below the field, on top
# of everything, whole, scrolling inside themselves, moving nothing.
RSpec.describe "The command bar's layout", type: :system do
  include_context "with demo data"

  let(:long_goal) { "Investigate why Kaveri Bank UPI payments failed this morning for Urban Threads and Tiffin Tales" }
  let(:pages) { { "the dashboard" => app_path, "a goal's workspace" => app_path(goal: "Investigate today's failed transactions"), "the home page" => root_path } }

  # Everything wrong with the field and its open list, in words.
  def problems
    page.evaluate_script(<<~JS)
      (() => {
        const input = document.getElementById("goal-input"), bar = input.closest(".command-bar"), out = []
        const rect = (el) => el && el.offsetParent !== null ? el.getBoundingClientRect() : null
        const style = getComputedStyle(input), box = rect(input)
        const left = box.left + parseFloat(style.borderLeftWidth) + parseFloat(style.paddingLeft)
        const right = box.right - parseFloat(style.borderRightWidth) - parseFloat(style.paddingRight)
        const icon = rect(bar.querySelector(".command-icon")), hint = rect(bar.querySelector(".command-hint"))
        if (icon && icon.right > left - 2) out.push("text runs under the icon")
        if (hint && hint.left < right + 2 && hint.top < box.bottom && hint.bottom > box.top) out.push("text runs under the Ctrl K hint")
        if (style.textOverflow !== "ellipsis") out.push("the placeholder is not ellipsised")
        if (input.scrollWidth <= input.clientWidth) out.push("the long goal does not scroll inside the field")
        const list = bar.querySelector(".suggest"), at = rect(list)
        if (!at) return out.concat("the suggestions are not open")
        if (at.top < box.bottom || at.top > box.bottom + 12) out.push("the suggestions are not directly below the field")
        if (at.left < 0 || at.right > innerWidth || at.bottom > innerHeight) out.push("the suggestions run off the window")
        for (let fx = 0.05; fx < 1; fx += 0.15) for (let fy = 0.05; fy < 1; fy += 0.15) {
          const hit = document.elementFromPoint(at.left + fx * at.width, at.top + fy * at.height)
          if (hit && !list.contains(hit)) { out.push(`the suggestions are covered by .${hit.className || hit.tagName}`); break }
        }
        for (let a = list.parentElement; a && a !== document.body; a = a.parentElement) {
          const s = getComputedStyle(a), r = a.getBoundingClientRect()
          const clips = s.overflowX !== "visible" || s.overflowY !== "visible" || s.clipPath !== "none"
          if (clips && (at.top < r.top || at.bottom > r.bottom || at.left < r.left || at.right > r.right)) out.push(`the suggestions are clipped by .${a.className}`)
        }
        if (getComputedStyle(list).overflowY === "visible") out.push("the suggestions cannot scroll")
        return out
      })()
    JS
  end

  def widget_spots = page.evaluate_script("[...document.querySelectorAll('.widget, .chip')].slice(0, 4).map((w) => { const b = w.getBoundingClientRect(); return [Math.round(b.left), Math.round(b.top)] })")

  # Reaches the field as a visitor would: on a phone through the bar's
  # toggle; past the overlay sidebar with Ctrl K; otherwise by clicking it.
  def type_into_field(text)
    toggle = all(".bar-toggle", visible: true).first
    toggle&.click
    if page.has_css?(".scrim", visible: true, wait: 0)
      find("body").send_keys([ :control, "k" ])
      expect(page).to have_css("#goal-input:focus")
      page.driver.browser.switch_to.active_element.send_keys(text)
    else
      find_by_id("goal-input").click
      find_by_id("goal-input").send_keys(text)
    end
    expect(page).to have_css(".suggest:not([hidden])")
  end

  [ [ 390, 844 ], [ 1366, 768 ], [ 1440, 900 ] ].each do |width, height|
    it "at #{width} by #{height}, keeps a long goal inside the field and opens its suggestions below it, on top and whole" do
      resize_window(width, height)
      found = []
      %w[light dark].product(%w[expanded collapsed], pages.keys).each do |theme, rail, where|
        next if where == "the home page" && rail == "collapsed" # no sidebar there
        visit app_path
        page.execute_script("localStorage.setItem('theme', '#{theme}'); localStorage.setItem('morph.rail', '#{rail}')")
        visit pages.fetch(where)
        expect(page).to have_css("#goal-input", visible: :all)
        wait_for_entrance if where == "the home page"
        # Below 1400 px the sidebar is always an icon rail (see the README);
        # forced open there it lies over the page with a scrim, and the
        # field is still reached with Ctrl K, so that case is checked too.
        if rail == "expanded" && width >= 900 && page.evaluate_script("document.documentElement.dataset.rail === 'collapsed'")
          page.execute_script("document.querySelector(\"[data-action*='toggleRail']\")?.click()") # the home page has no sidebar
        end
        page.execute_script("const i = document.getElementById('goal-input'); i.value = ''; i.dispatchEvent(new Event('input', { bubbles: true }))")
        before = widget_spots
        type_into_field(long_goal)
        found += problems.map { |problem| "#{where}, #{theme}, sidebar #{rail}: #{problem}" }
        found << "#{where}, #{theme}, sidebar #{rail}: the page moved when the suggestions opened" if widget_spots != before
      end
      expect(found).to be_empty
    end
  end
end
