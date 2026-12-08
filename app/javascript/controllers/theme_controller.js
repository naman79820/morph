import { Controller } from "@hotwired/stimulus"

// Cycles the colour theme: light -> dark -> system -> light. Light is the
// default; "system" follows prefers-color-scheme. The choice is stored in
// localStorage and applied before first paint (see the layout). The
// button's label always names the theme in use.
const ORDER = ["light", "dark", "system"]
const NAMES = { light: "Light", dark: "Dark", system: "System" }

export default class extends Controller {
  static targets = ["label", "button"]

  connect() {
    this.render(this.current())
  }

  toggle() {
    const next = ORDER[(ORDER.indexOf(this.current()) + 1) % ORDER.length]
    try {
      localStorage.setItem("theme", next)
    } catch (error) {
      // Private browsing: the choice lasts for this page only.
    }
    if (next === "system") delete document.documentElement.dataset.theme
    else document.documentElement.dataset.theme = next
    this.render(next)
  }

  current() {
    return document.documentElement.dataset.theme || "system"
  }

  render(theme) {
    this.labelTarget.textContent = NAMES[theme]
  }
}
