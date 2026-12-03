import { Controller } from "@hotwired/stimulus"

// The accessibility profile selector in the header. Stores the choice for
// this visitor, marks the page with it (the stylesheet reads data-profile)
// and tells the morph controller, which asks for a new plan: a profile
// changes the layout, not only the styling.
export default class extends Controller {
  static targets = ["select"]
  static values = { url: String }

  async choose() {
    const profile = this.selectTarget.value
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
