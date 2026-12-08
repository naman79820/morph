import { Controller } from "@hotwired/stimulus"
import { still } from "./still"

// The home page below the hero:
//   - sections and cards rise in once as they scroll into view, and the
//     figures in "How it works" and the numbers play then (the stylesheet
//     does the motion; this only marks what has been seen),
//   - cards tilt a little toward a mouse pointer.
// With motion not wanted, neither happens: the head never sets data-reveal,
// so everything is drawn in its final state.
const TILT_DEG = 2.5

export default class extends Controller {
  connect() {
    if (!document.documentElement.hasAttribute("data-reveal")) return
    // Seen means clear of the window's bottom edge by 12% of its height, but
    // never by more than 96px: the last cards on the page cannot scroll any
    // higher than the footer lets them, so in a very tall window a bare
    // percentage would leave them unseen (and so undrawn) for good.
    const clear = Math.round(Math.min(window.innerHeight * 0.12, 96))
    this.observer = new IntersectionObserver((entries) => entries.forEach((entry) => {
      if (!entry.isIntersecting) return
      entry.target.dataset.shown = ""
      this.observer.unobserve(entry.target)
    }), { rootMargin: `0px 0px -${clear}px 0px` })
    this.element.querySelectorAll("[data-reveal]").forEach((element) => this.observer.observe(element))
    this.tilts = matchMedia("(hover: hover) and (pointer: fine)").matches && !still()
  }

  disconnect() {
    this.observer?.disconnect()
  }

  // ---- Tilt toward the pointer (a mouse only; transform only) -----------------

  tiltStart(event) {
    if (!this.tilts || event.pointerType !== "mouse") return
    this.box = event.currentTarget.getBoundingClientRect() // measured once, not on every move
  }

  tilt(event) {
    if (!this.box || event.pointerType !== "mouse") return
    const x = (event.clientX - this.box.left) / this.box.width - 0.5
    const y = (event.clientY - this.box.top) / this.box.height - 0.5
    event.currentTarget.style.transform = `perspective(900px) rotateX(${(-y * TILT_DEG).toFixed(2)}deg) rotateY(${(x * TILT_DEG).toFixed(2)}deg)`
  }

  tiltEnd(event) {
    this.box = null
    event.currentTarget.style.transform = ""
  }
}
