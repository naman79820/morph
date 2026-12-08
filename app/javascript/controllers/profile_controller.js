import { Controller } from "@hotwired/stimulus"

// The accessibility profile menu in the sidebar: a button that opens the
// five profiles as radio buttons. Choosing one stores it for this visitor,
// marks the page with it (the stylesheet reads data-profile) and tells the
// morph controller, which asks for a new plan: a profile changes the
// layout, not only the styling. Escape, or a click outside, closes the
// menu; Escape puts focus back on its button.
export default class extends Controller {
  static targets = ["summary", "current", "option"]
  static values = { url: String }

  connect() {
    this.outside = (event) => {
      if (this.element.open && !this.element.contains(event.target)) this.element.open = false
    }
    document.addEventListener("click", this.outside)
  }

  disconnect() {
    document.removeEventListener("click", this.outside)
  }

  close(event) {
    if (!this.element.open) return
    event.preventDefault()
    event.stopPropagation() // Escape here closes the menu, nothing else
    this.element.open = false
    this.summaryTarget.focus()
  }

  async choose(event) {
    const profile = event.target.value
    this.currentTarget.textContent = event.target.closest("label").textContent.trim()
    document.documentElement.dataset.profile = profile
    try {
      await fetch(this.urlValue, {
        method: "PATCH",
        headers: {
          "Content-Type": "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "",
        },
        body: JSON.stringify({ profile }),
      })
    } finally {
      // Re-plan even if storing failed: the choice still applies to this page.
      window.dispatchEvent(new CustomEvent("morph:profile", { detail: { profile } }))
    }
  }
}
