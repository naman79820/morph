import { Controller } from "@hotwired/stimulus"

// Cycles the colour theme: system -> light -> dark -> system.
// The choice is stored in localStorage; "system" follows prefers-color-scheme.
const ORDER = ["system", "light", "dark"]

export default class extends Controller {
  static targets = ["label", "button"]

  connect() {
    this.render(this.current())
  }

  toggle() {
    const next = ORDER[(ORDER.indexOf(this.current()) + 1) % ORDER.length]
    if (next === "system") {
      localStorage.removeItem("theme")
      delete document.documentElement.dataset.theme
    } else {
      localStorage.setItem("theme", next)
      document.documentElement.dataset.theme = next
    }
    this.render(next)
  }

  current() {
    return document.documentElement.dataset.theme || "system"
  }

  render(theme) {
    this.labelTarget.textContent = theme
    this.buttonTarget.setAttribute("aria-pressed", String(theme !== "system"))
  }
}
