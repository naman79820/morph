import { Controller } from "@hotwired/stimulus"

// "Time a task": measures how long, and how many clicks, it takes to find
// the root cause of today's failed payments, on the static dashboard or in
// the morphed workspace.
//
// A run always starts from the full dashboard, scrolled to the top.
//   - Static dashboard: the command bar is hidden, so nothing can morph.
//   - Morphed workspace: the timer submits the flagship goal itself, as the
//     first action, and counts it as one click. The time the morph takes
//     is inside the measurement.
// The clock stops when the visitor presses "Root cause found". They then
// say which bank and payment method was the cause; the server checks it.
//
// Clicks are real activations anywhere on the page (mouse, touch or
// keyboard), except on the timer's own controls. Nothing is recorded
// until the visitor saves the run, and only real runs are ever shown.
export default class extends Controller {
  static targets = ["dialog", "strip", "mode", "clock", "clicks", "running", "answer", "bank", "method", "results", "status", "error"]
  static values = { url: String, goal: String }

  connect() {
    this.count = this.count.bind(this)
    document.addEventListener("click", this.count, true)
    // "Time a task" on the home page links here with ?timer=open.
    const params = new URLSearchParams(window.location.search)
    if (params.get("timer") === "open") {
      params.delete("timer")
      const rest = params.toString()
      window.history.replaceState(window.history.state, "", window.location.pathname + (rest ? `?${rest}` : ""))
      this.open()
    }
  }

  disconnect() {
    document.removeEventListener("click", this.count, true)
    clearInterval(this.ticker)
  }

  open() {
    if (this.run) return // a run is in progress: its controls are already on screen
    this.dialogTarget.showModal()
  }

  close() {
    this.dialogTarget.close()
  }

  async start(event) {
    const mode = event.params.mode
    this.dialogTarget.close()
    this.statusTarget.textContent = ""
    await this.backToDashboard()
    window.scrollTo(0, 0)

    this.run = { mode, clicks: 0, started: performance.now(), stopped: false }
    document.documentElement.dataset.timing = mode
    this.modeTarget.textContent = event.params.label
    this.runningTarget.hidden = false
    this.answerTarget.hidden = true
    this.errorTarget.textContent = ""
    this.stripTarget.hidden = false
    this.show()
    this.ticker = setInterval(() => this.show(), 100)

    if (mode === "workspace") {
      // Stating the goal is the first action of this mode, and one click.
      this.run.clicks = 1
      this.show()
      const input = document.getElementById("goal-input")
      input.value = this.goalValue
      input.form.requestSubmit()
    }
  }

  // Counts one activation, unless it was on the timer itself or was made
  // by a script (the morph controller passes clicks on during a morph).
  count(event) {
    if (!this.run || this.run.stopped || !event.isTrusted) return
    if (event.target.closest?.("[data-timer-ignore]")) return
    this.run.clicks += 1
    this.show()
  }

  // "Root cause found": the clock and the click count stop here.
  found() {
    if (!this.run || this.run.stopped) return
    this.run.duration = Math.round(performance.now() - this.run.started)
    this.run.stopped = true
    clearInterval(this.ticker)
    this.show()
    this.runningTarget.hidden = true
    this.answerTarget.hidden = false
    this.bankTarget.value = ""
    this.methodTarget.value = ""
    this.bankTarget.focus()
  }

  async save(event) {
    event.preventDefault()
    if (!this.run?.stopped) return
    if (!this.bankTarget.value || !this.methodTarget.value) {
      this.errorTarget.textContent = "Choose the bank and the payment method."
      return
    }
    const viewport = document.getElementById("dashboard-grid")?.dataset.viewport
    try {
      const response = await fetch(this.urlValue, {
        method: "POST",
        headers: {
          "Content-Type": "application/json", Accept: "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "",
        },
        body: JSON.stringify({ mode: this.run.mode, clicks: this.run.clicks, duration_ms: this.run.duration,
                               bank: this.bankTarget.value, method: this.methodTarget.value, viewport }),
      })
      if (!response.ok) throw new Error(`answered ${response.status}`)
      const saved = await response.json()
      this.finish(`Recorded: ${saved.seconds} s and ${saved.clicks} clicks. ${saved.correct
        ? "That is the planted cause."
        : "That is not the planted cause, so this run is listed but left out of the averages."}`)
    } catch (error) {
      // Keep the run on screen so it can be saved again.
      this.errorTarget.textContent = "Could not save this run. Check the connection and press Save again."
    }
  }

  // Cancel or discard: nothing is recorded.
  discard() {
    this.finish("Run discarded. Nothing was recorded.")
  }

  finish(message) {
    clearInterval(this.ticker)
    this.run = null
    delete document.documentElement.dataset.timing
    this.stripTarget.hidden = true
    this.statusTarget.textContent = message
    this.resultsTarget.reload() // the panel shows the new run and averages
    this.dialogTarget.showModal()
  }

  show() {
    const elapsed = this.run.stopped ? this.run.duration : performance.now() - this.run.started
    this.clockTarget.textContent = `${(elapsed / 1000).toFixed(1)} s`
    this.clicksTarget.textContent = `${this.run.clicks} ${this.run.clicks === 1 ? "click" : "clicks"}`
  }

  // Every run starts from the same place: the full dashboard, at rest.
  async backToDashboard() {
    const grid = document.getElementById("dashboard-grid")
    const atRest = () => grid.dataset.goal === "" && grid.dataset.state === "idle"
    if (!atRest() && grid.dataset.goal !== "") document.querySelector(".return-link")?.click()
    const deadline = performance.now() + 10000
    while (!atRest() && performance.now() < deadline) await new Promise((resolve) => setTimeout(resolve, 50))
  }
}
