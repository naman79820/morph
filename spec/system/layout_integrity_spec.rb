require "rails_helper"

# Nothing runs off the side of the page, and no text overlaps, is cut off or
# scrolls sideways in the KPI cards or the sidebar: in every accessibility
# profile, at a phone (390), a small laptop window (975), a common laptop
# (1366) and a desktop (1440), on the dashboard and in the flagship goal's
# workspace, with the sidebar closed and open.
RSpec.describe "Layout integrity in every profile", type: :system do
  include_context "with demo data"

  # Everything wrong on screen, in words. Text that a card drops whole (its
  # details, when they do not fit) is clipped away entirely, not cut off,
  # and is not counted; text cut part-way is. A one-line entry may end in an
  # ellipsis only where it has a tooltip with the full text.
  let(:problems_js) do
    <<~JS
    (() => {
      const out = []
      const root = document.documentElement, vw = root.clientWidth
      if (root.scrollWidth > vw + 1) out.push(`the page scrolls sideways by ${root.scrollWidth - vw}px`)
      const name = (el) => `${el.tagName.toLowerCase()}${el.id ? "#" + el.id : ""}${el.classList.length ? "." + [...el.classList].slice(0, 2).join(".") : ""}`
      // Shown, and not text kept for screen readers only (a 1-pixel box).
      const tiny = (el) => { for (let a = el; a && a !== document.body; a = a.parentElement) { const r = a.getBoundingClientRect(); if (r.width <= 1 && r.height <= 1) return true } return false }
      const shown = (el) => el.checkVisibility({ opacityProperty: true, visibilityProperty: true }) && !el.closest(".sr-only, [inert]") && !tiny(el)
      const clippers = (el) => {
        const list = []
        for (let a = el.parentElement; a && a !== document.body; a = a.parentElement) {
          const s = getComputedStyle(a)
          if (s.overflowX !== "visible" || s.overflowY !== "visible" || s.clipPath !== "none") list.push(a)
        }
        return list
      }
      // A clipping box, grown by its overflow-clip-margin.
      const clipBox = (c) => {
        const b = c.getBoundingClientRect(), m = parseFloat(getComputedStyle(c).overflowClipMargin) || 0
        return { left: b.left - m, right: b.right + m, top: b.top - m, bottom: b.bottom + m }
      }
      const outside = (r, b) => r.right <= b.left + 1 || r.left >= b.right - 1 || r.bottom <= b.top + 1 || r.top >= b.bottom - 1
      const inside = (r, b) => r.left >= b.left - 1 && r.right <= b.right + 1 && r.top >= b.top - 1 && r.bottom <= b.bottom + 1
      const scrolls = (c) => { const s = getComputedStyle(c); return [s.overflowX, s.overflowY].some((o) => o === "auto" || o === "scroll") }
      // What the eye sees: each line of text and each control or chart,
      // unless clipped away whole. In a scrolling list only the part in view counts.
      const boxes = (scope, label) => {
        const list = []
        const add = (rect, el, text) => {
          let r = { left: rect.left, right: rect.right, top: rect.top, bottom: rect.bottom }
          if (r.right - r.left < 1 || r.bottom - r.top < 1) return
          for (const c of clippers(el)) {
            const b = clipBox(c)
            if (outside(r, b)) return
            if (inside(r, b)) continue
            if (!scrolls(c)) { out.push(`${label}: "${text}" is cut off by ${name(c)}`); return }
            r = { left: Math.max(r.left, b.left), right: Math.min(r.right, b.right), top: Math.max(r.top, b.top), bottom: Math.min(r.bottom, b.bottom) }
          }
          list.push({ r, el, text })
        }
        const walker = document.createTreeWalker(scope, NodeFilter.SHOW_TEXT)
        for (let node = walker.nextNode(); node; node = walker.nextNode()) {
          const el = node.parentElement
          if (!node.textContent.trim() || !shown(el) || el.closest("svg")) continue
          const range = document.createRange()
          range.selectNodeContents(node)
          for (const r of range.getClientRects()) add(r, el, node.textContent.trim().slice(0, 30))
        }
        scope.querySelectorAll("button, summary, .kpi-spark").forEach((el) => { if (shown(el)) add(el.getBoundingClientRect(), el, `<${name(el)}>`) })
        return list
      }
      const overlaps = (a, b) => Math.min(a.right, b.right) - Math.max(a.left, b.left) > 2 && Math.min(a.bottom, b.bottom) - Math.max(a.top, b.top) > 2
      const check = (scope, label) => {
        const list = boxes(scope, label)
        for (let i = 0; i < list.length; i++) for (let j = i + 1; j < list.length; j++) {
          const a = list[i], b = list[j]
          if (a.el === b.el || a.el.contains(b.el) || b.el.contains(a.el)) continue
          if (overlaps(a.r, b.r)) out.push(`${label}: "${a.text}" overlaps "${b.text}"`)
        }
        const edge = scope.getBoundingClientRect()
        for (const b of list) if (!inside(b.r, edge)) { out.push(`${label}: "${b.text}" sticks out of it`); break }
        for (const el of scope.querySelectorAll("*")) {
          if (!shown(el) || el.clientWidth === 0) continue
          const s = getComputedStyle(el)
          if (["auto", "scroll"].includes(s.overflowX) && el.scrollWidth > el.clientWidth + 1) out.push(`${label}: ${name(el)} scrolls sideways`)
          const texty = [...el.childNodes].some((n) => n.nodeType === 3 && n.textContent.trim())
          const tooltip = el.closest("[title]")?.title === el.textContent.trim()
          if (texty && !tooltip && s.overflowX !== "visible" && el.scrollWidth > el.clientWidth + 1) out.push(`${label}: "${el.textContent.trim().slice(0, 30)}" is truncated`)
        }
      }
      // Anything past the right edge of the window that nothing clips.
      for (const el of document.querySelectorAll(".shell-main *, .sidebar")) {
        if (!shown(el) || getComputedStyle(el).position === "fixed") continue
        const r = el.getBoundingClientRect()
        if (r.width > 0 && r.right > vw + 1 && !clippers(el).some((c) => c.getBoundingClientRect().right <= vw + 1)) { out.push(`${name(el)} runs ${Math.round(r.right - vw)}px past the window`); break }
      }
      document.querySelectorAll(".widget:not([hidden]):has(.kpi)").forEach((card) => { if (shown(card)) check(card, `the ${card.dataset.widgetId} card`) })
      const side = document.querySelector(".sidebar")
      if (side && shown(side) && side.getBoundingClientRect().width > 120) check(side, "the sidebar")
      return [...new Set(out)]
    })()
    JS
  end

  profiles = { "default" => "Default", "low_vision" => "Low vision", "keyboard_only" => "Keyboard only",
               "reduced_motion" => "Reduced motion", "simplified" => "Simplified" }
  widths = { 390 => 844, 975 => 800, 1366 => 768, 1440 => 900 }

  def settle
    expect(page).to have_css("#dashboard-grid[data-state='idle']")
    Timeout.timeout(5) { sleep 0.05 while page.evaluate_script("document.getAnimations().some((a) => a.playState === 'running' && a.effect?.getTiming().iterations !== Infinity)") }
  end

  # Opens the sidebar as this width shows it: the drawer on a phone, the
  # full sidebar over the page from the rail, or nothing to do when it is
  # already open beside the page.
  def open_sidebar(width)
    if width < 900
      find(".menu-button").click
    elsif page.evaluate_script("document.documentElement.dataset.rail === 'collapsed'")
      find(".rail-toggle").click
    end
    expect(page).to have_css(".sidebar .side-command .side-text", visible: :visible)
    settle
  end

  profiles.each do |profile, label|
    widths.each do |width, height|
      it "at #{width} pixels in the #{label} profile, nothing overflows, overlaps or is cut off" do
        visit app_path
        wait_for_goal("")
        choose_profile(label) unless profile == "default"
        width < 500 ? emulate_phone(width, height) : resize_window(width, height)
        found = []
        { "the dashboard" => app_path, "the flagship workspace" => app_path(goal: goal_text(:investigate_failures)) }.each do |where, path|
          visit path
          settle
          found += page.evaluate_script(problems_js).map { |problem| "#{where}: #{problem}" }
          open_sidebar(width)
          found += page.evaluate_script(problems_js).map { |problem| "#{where}, sidebar open: #{problem}" }
        end
        expect(found.uniq).to be_empty
      end
    end
  end
end
