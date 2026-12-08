import { Controller } from "@hotwired/stimulus"

// The home page's scene: the 20 widgets in miniature, moving between the
// planner's layouts (a CSS animation). This controller only
//   - pauses it on request, off screen and in a hidden tab, and
//   - names the miniatures for the hand-off: when the home page gives way
//     to the dashboard, each visible miniature takes the transition name of
//     its widget (widget-<id>) and the command bar takes "command", so the
//     browser flies them into the real widgets and the top bar.
// Whether the hand-off runs at all is decided in the layout's head (see
// layouts/_head.html.erb), which raises "morph:handoff" when it does.
export default class extends Controller {
  static targets = ["scene", "stage", "toggle", "command"]

  connect() {
    this.hidden = () => this.sceneTarget.toggleAttribute("data-tab-hidden", document.hidden)
    this.handoff = () => this.nameForHandoff()
    this.restored = (event) => { if (event.persisted) this.unname() } // back from the dashboard
    document.addEventListener("visibilitychange", this.hidden)
    document.addEventListener("morph:handoff", this.handoff)
    window.addEventListener("pageshow", this.restored)
    this.observer = new IntersectionObserver(([entry]) => this.sceneTarget.toggleAttribute("data-offscreen", !entry.isIntersecting))
    this.observer.observe(this.sceneTarget)
  }

  disconnect() {
    document.removeEventListener("visibilitychange", this.hidden)
    document.removeEventListener("morph:handoff", this.handoff)
    window.removeEventListener("pageshow", this.restored)
    this.observer.disconnect()
  }

  unname() {
    this.sceneTarget.removeAttribute("data-frozen")
    this.stageTarget.querySelectorAll(".scene-cell").forEach((cell) => { cell.style.viewTransitionName = "" })
    if (this.hasCommandTarget) this.commandTarget.style.viewTransitionName = ""
  }

  toggle() {
    const paused = this.sceneTarget.toggleAttribute("data-paused")
    this.toggleTarget.setAttribute("aria-pressed", String(paused))
  }

  // Only miniatures that can be seen are photographed: inside the stage and
  // not faded out in the layout on show. The rest stay out of the shot.
  nameForHandoff() {
    this.sceneTarget.setAttribute("data-frozen", "")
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
