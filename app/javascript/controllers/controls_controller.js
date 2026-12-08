import { Controller } from "@hotwired/stimulus"

// The Resolution actions widget's controls. The plan chooses which are
// offered, in what order and why (ControlPlanner); this copies that choice
// onto the list when the goal changes without reloading the widget, and
// simulates running one. Nothing is sent and no data changes: the control
// says so when it finishes.
const RUN_MS = 700 // how long a simulated run "works", not an animation

export default class extends Controller {
  static targets = ["list", "count", "scope", "status"]

  connect() {
    this.onPlan = (event) => this.show(event.detail.controls, event.detail.goal)
    document.addEventListener("morph:planned", this.onPlan)
    this.timers = new Set()
  }

  disconnect() {
    document.removeEventListener("morph:planned", this.onPlan)
    this.timers.forEach(clearTimeout)
  }

  // controls: [{ key, reason, score }] best first. Chosen rows move into the
  // plan's order (in the DOM, so the tab order matches); the rest hide.
  show(controls, goal) {
    const rows = new Map([...this.listTarget.children].map((row) => [row.dataset.control, row]))
    controls.forEach(({ key, reason }) => {
      const row = rows.get(key)
      if (!row) return
      row.hidden = false
      row.querySelector(".control-reason").textContent = reason || ""
      this.listTarget.append(row)
      rows.delete(key)
    })
    rows.forEach((row) => { row.hidden = true; this.listTarget.append(row) })
    this.countTarget.textContent = controls.length
    this.scopeTarget.textContent = goal ? "this goal" : "the open alerts"
  }

  run(event) {
    const row = event.currentTarget.closest(".control")
    if (row.dataset.state !== "idle") return
    const title = row.querySelector(".feed-title").textContent
    row.dataset.state = "running"
    event.currentTarget.setAttribute("aria-disabled", "true")
    row.querySelector(".control-label").textContent = "Running…"
    const timer = setTimeout(() => {
      this.timers.delete(timer)
      row.dataset.state = "done"
      row.querySelector(".control-label").textContent = "Done"
      row.querySelector(".control-done").hidden = false
      this.statusTarget.textContent = `${title}: simulated. Nothing was sent and no data changed.`
    }, RUN_MS)
    this.timers.add(timer)
  }
}
