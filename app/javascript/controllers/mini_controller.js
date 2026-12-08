import { Controller } from "@hotwired/stimulus"
import { still } from "./still"

// A miniature the visitor drives: buttons choose a layout, and (before and
// after) a slider scrubs between the first two. Every layout is the
// planner's own (HeroScene); this only says which one is on show.
//
// A layout whose plan asks for no motion (reduced motion, simplified) is
// reached as the real page reaches it: a quick cross-fade, no travel. So is
// every layout when motion is not wanted at all.
const FADE_MS = 130

export default class extends Controller {
  static targets = ["stage", "button", "range", "note"]
  static values = { moves: Array, notes: Array }

  show({ params: { frame } }) {
    this.go(frame)
  }

  go(k) {
    const stage = this.stageTarget
    this.press((frame) => frame === k)
    if (this.hasRangeTarget) this.describe(k * 100)
    if (this.hasNoteTarget && this.noteTarget.textContent !== this.notesValue[k]) this.say(this.notesValue[k])
    clearTimeout(this.fading)
    if (still() || this.movesValue[k] === false) {
      stage.dataset.fade = ""
      this.fading = setTimeout(() => {
        this.place(k)
        requestAnimationFrame(() => requestAnimationFrame(() => delete stage.dataset.fade))
      }, FADE_MS)
    } else {
      delete stage.dataset.fade
      this.place(k)
    }
  }

  // The note under the miniature: the new words settle in rather than
  // replacing the old ones in one frame (opacity and transform; its box is
  // sized for the longest note, so nothing else moves).
  say(note) {
    this.noteTarget.textContent = note
    if (still()) return
    this.noteTarget.animate([{ opacity: 0, transform: "translateY(3px)" }, { opacity: 1, transform: "none" }],
                            { duration: 220, easing: "cubic-bezier(0.23, 1, 0.32, 1)" })
  }

  place(k) {
    delete this.stageTarget.dataset.scrub
    this.stageTarget.dataset.frame = k
  }

  // The slider: the cards follow it directly, between the two layouts.
  scrub() {
    const value = Number(this.rangeTarget.value)
    clearTimeout(this.fading)
    delete this.stageTarget.dataset.fade
    this.stageTarget.dataset.scrub = ""
    this.stageTarget.style.setProperty("--t", value / 100)
    this.press((frame) => frame * 100 === value)
    this.describe(value)
  }

  press(test) {
    this.buttonTargets.forEach((button) => button.setAttribute("aria-pressed", String(test(Number(button.dataset.miniFrameParam)))))
  }

  describe(value) {
    this.rangeTarget.value = value
    this.rangeTarget.setAttribute("aria-valuetext",
      value === 0 ? "The dashboard" : value === 100 ? "The workspace" : `${value}% of the way to the workspace`)
  }
}
