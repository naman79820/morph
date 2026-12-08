import { Controller } from "@hotwired/stimulus"
import { still } from "./still"

// The home page's hero, as a demonstration of the whole idea, in a loop:
//   1. a goal is "typed" into the command bar (a picture over the field,
//      never its value: each character fades in, CSS only),
//   2. the rules tier's tokens for it appear under the bar,
//   3. the miniature moves into the layout the planner gives that goal,
// then the next sample goal, and back to the dashboard.
//
// It holds still while the pointer is over the scene or the field, while
// anything in the hero has focus, when paused with the button, off screen and
// in a hidden tab. It stops for good once the visitor types: nothing moves
// while someone is typing. With motion not wanted it never starts, and the
// stylesheet shows the first goal's tokens and layout, still.
//
// It also names the miniatures for the hand-off: when the home page gives way
// to the dashboard, each visible miniature takes the transition name of its
// widget (widget-<id>) and the command bar takes "command", so the browser
// flies them into the real widgets and the top bar. Whether the hand-off runs
// at all is decided in the layout's head (layouts/_head.html.erb), which
// raises "morph:handoff" when it does.
const START_MS = 1500  // after the headline has risen in
const AFTER_TYPING_MS = 260
const TOKEN_MS = 70    // between tokens, as they rise in (scene.css)
const SETTLE_MS = 300  // tokens rest a moment before the widgets move
const HOLD_MS = 2800   // the new layout, with its goal, before the next goal
const LEAVE_MS = 260   // the goal and its tokens fade before the next is typed
const DASHBOARD_MS = 2400

export default class extends Controller {
  static targets = ["scene", "stage", "toggle", "command", "input", "ghost", "reading"]
  static values = { typing: Array }

  connect() {
    this.reasons = new Set() // why it is holding still, if it is
    this.hidden = () => this.hold("tab", document.hidden)
    this.handoff = () => this.nameForHandoff()
    this.restored = (event) => { if (event.persisted) this.unname() } // back from the dashboard
    document.addEventListener("visibilitychange", this.hidden)
    document.addEventListener("morph:handoff", this.handoff)
    window.addEventListener("pageshow", this.restored)
    this.observer = new IntersectionObserver(([entry]) => this.hold("offscreen", !entry.isIntersecting))
    this.observer.observe(this.sceneTarget)

    if (still()) return
    this.element.dataset.demo = ""
    this.later(START_MS, () => this.type(1))
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.hidden)
    document.removeEventListener("morph:handoff", this.handoff)
    window.removeEventListener("pageshow", this.restored)
    this.observer.disconnect()
    clearTimeout(this.timer)
  }

  // ---- The loop ---------------------------------------------------------------

  type(k) {
    this.show(this.ghostTargets, k)
    this.follow(k)
    this.later(this.typingValue[k - 1] + AFTER_TYPING_MS, () => {
      this.show(this.readingTargets, k)
      const tokens = this.readingTargets[k - 1].children.length
      this.later(tokens * TOKEN_MS + SETTLE_MS, () => {
        this.stageTarget.dataset.frame = k
        this.later(HOLD_MS, () => {
          this.element.dataset.leaving = ""
          this.later(LEAVE_MS, () => {
            delete this.element.dataset.leaving
            this.scroll?.cancel()
            this.show(this.ghostTargets, 0)
            this.show(this.readingTargets, 0)
            if (k < this.typingValue.length) return this.type(k + 1)
            this.stageTarget.dataset.frame = 0
            this.later(DASHBOARD_MS, () => this.type(1))
          })
        })
      })
    })
  }

  // A goal longer than the field (on a phone) slides left as it is typed,
  // from the moment it reaches the edge, as a real field scrolls to keep
  // the caret in view. Transform only.
  follow(k) {
    this.scroll?.cancel()
    const line = this.ghostTargets[k - 1], room = line.parentElement.clientWidth
    const over = line.scrollWidth - room
    if (over <= 0) return
    const edge = [...line.querySelectorAll(".ghost-ch")].find((ch) => ch.offsetLeft + ch.offsetWidth > room)
    const from = parseFloat(edge?.style.getPropertyValue("--t")) || 0
    this.scroll = line.animate([{ transform: "none" }, { transform: `translateX(${-over}px)` }],
                               { delay: from, duration: Math.max(1, this.typingValue[k - 1] - from), easing: "linear", fill: "forwards" })
    if (this.reasons.size > 0) this.scroll.pause()
  }

  // Marks the k-th line (1-based) as the one on show; 0 for none.
  show(targets, k) {
    targets.forEach((target, index) => target.toggleAttribute("data-on", index + 1 === k))
  }

  // One step at a time, so a pause can stop the clock and resume it.
  later(ms, step) {
    this.step = step
    this.left = ms
    this.run()
  }

  run() {
    clearTimeout(this.timer)
    if (!this.step || this.reasons.size > 0) return
    this.due = performance.now() + this.left
    this.timer = setTimeout(() => { const step = this.step; this.step = null; step() }, this.left)
  }

  hold(reason, on) {
    const was = this.reasons.size > 0
    if (on) this.reasons.add(reason)
    else this.reasons.delete(reason)
    const now = this.reasons.size > 0
    if (was === now) return
    this.element.toggleAttribute("data-paused", now) // the stylesheet pauses the typing and tokens
    if (now) {
      clearTimeout(this.timer)
      if (this.step) this.left = Math.max(0, this.due - performance.now())
      if (this.scroll?.playState === "running") this.scroll.pause()
    } else {
      if (this.scroll?.playState === "paused") this.scroll.play()
      this.run()
    }
  }

  // ---- What stops it ----------------------------------------------------------

  hover() { this.hold("pointer", true) }
  unhover() { this.hold("pointer", false) }

  // Focus anywhere in the hero holds it, except on the pause button itself,
  // which must be able to start it again.
  focused(event) {
    if (event.target === this.toggleTarget) return
    this.hold("focus", true)
    if (event.target === this.inputTarget) this.element.dataset.user = "" // the field is the visitor's now
  }

  blurred(event) {
    if (this.element.contains(event.relatedTarget) && event.relatedTarget !== this.toggleTarget) return
    this.hold("focus", false)
    if (!this.inputTarget.value) delete this.element.dataset.user
  }

  // The visitor typed: the demonstration stops for good.
  typed() {
    this.element.dataset.user = ""
    this.hold("typed", true)
  }

  toggle() {
    const paused = this.toggleTarget.getAttribute("aria-pressed") !== "true"
    this.toggleTarget.setAttribute("aria-pressed", String(paused))
    this.hold("button", paused)
  }

  // ---- The hand-off -------------------------------------------------------------

  unname() {
    this.hold("handoff", false)
    this.stageTarget.querySelectorAll(".scene-cell").forEach((cell) => { cell.style.viewTransitionName = "" })
    if (this.hasCommandTarget) this.commandTarget.style.viewTransitionName = ""
  }

  // Only miniatures that can be seen are photographed: inside the stage and
  // not faded out in the layout on show. The rest stay out of the shot.
  nameForHandoff() {
    this.hold("handoff", true)
    const stage = this.stageTarget.getBoundingClientRect()
    const onScreen = stage.bottom > 0 && stage.top < window.innerHeight
    this.stageTarget.querySelectorAll(".scene-cell").forEach((cell) => {
      const box = cell.getBoundingClientRect()
      const seen = onScreen && Number(getComputedStyle(cell).opacity) > 0.2 &&
                   box.top < stage.bottom && box.bottom > stage.top && box.width > 0
      cell.style.viewTransitionName = seen ? `widget-${cell.dataset.widgetId}` : "none"
    })
    if (this.hasCommandTarget) this.commandTarget.style.viewTransitionName = "command"
  }
}
