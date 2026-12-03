import { Controller } from "@hotwired/stimulus"

// The morph renderer. It decides nothing: it asks the server for a
// LayoutPlan (POST /morph) and copies that plan onto the page.
//
//   choose a goal -> fetch plan -> startViewTransition(apply plan) -> reload widget data
//
// Applying a plan only changes where things are: each widget's grid
// position, spans, size variant and DOM order, the step headings, the step
// navigation and the dock. Because every widget (and every dock chip) has
// its own view-transition-name, the browser animates each one from its old
// box to its new one. Without the View Transitions API the same changes
// are applied at once.
//
// Pins (restored widgets) and dismissals are held in memory per task type
// and sent with each request; a later task stores them on the server.

const PHONE = window.matchMedia("(max-width: 640px)")
const TABLET = window.matchMedia("(max-width: 1100px)")
const FRAME_TIMEOUT_MS = 5000

export default class extends Controller {
  static targets = ["bar", "return", "goals", "active", "goalTitle", "goalText", "stepper", "grid",
                    "dock", "dockList", "dockCount", "status", "headingTemplate", "stepTemplate", "chipTemplate"]
  static values = { goal: String, goals: Object, plan: Object, url: String, widgetUrl: String }

  connect() {
    this.goal = this.goalValue || null // the active sample goal's name, or null on the dashboard
    this.plan = this.planValue         // the plan currently on screen
    this.pins = {}                     // task type -> Set of widget ids
    this.dismissals = {}               // task type -> Set of widget ids
    this.ticket = 0                    // increases with every morph; a stale response is dropped

    this.listeners = [
      // Turbo Drive is switched off (see application.js), so the history
      // entries pushed here are ours alone to follow.
      [window, "popstate", () => this.followUrl()],
      [document, "keydown", (event) => this.onKeydown(event)],
      [window, "scroll", () => this.markCurrentStep(), { passive: true }],
      [window, "resize", () => this.measureBars()],
      [PHONE, "change", () => this.viewportChanged()],
      [TABLET, "change", () => this.viewportChanged()],
    ]
    this.listeners.forEach(([target, type, handler, options]) => target.addEventListener(type, handler, options))

    this.rememberViewport()
    this.measureBars()
    this.markCurrentStep()
    // The server planned for the viewport in the cookie. If that was wrong
    // (first visit on a phone, say), correct it straight away, unanimated.
    if (this.goal && this.plan.viewport !== this.viewport()) this.morph(this.goal, { push: false, animate: false })
  }

  disconnect() {
    this.listeners.forEach(([target, type, handler, options]) => target.removeEventListener(type, handler, options))
  }

  // ---- Actions -----------------------------------------------------------------

  // A goal chip. It is a real link, so it still works without JavaScript.
  choose(event) {
    if (this.isModifiedClick(event)) return
    event.preventDefault()
    const goal = event.params.goal
    if (goal === this.goal) return
    this.morph(goal, { focus: () => this.goalTitleTarget.focus({ preventScroll: true }) })
  }

  returnToDashboard(event) {
    if (event && this.isModifiedClick(event)) return
    event?.preventDefault()
    if (!this.goal) return
    this.morph(null, { focus: () => this.goalsTarget.querySelector("a")?.focus({ preventScroll: true }) })
  }

  // A dock chip: bring the widget back by pinning it for this task type.
  restore(event) {
    const id = event.params.widget
    const task = this.taskType()
    if (!task) return
    this.setFor(this.pins, task).add(id)
    this.setFor(this.dismissals, task).delete(id)
    this.morph(this.goal, { push: false, focus: () => this.widget(id)?.focus({ preventScroll: true }) })
  }

  // A widget's dismiss button: park it for this task type.
  dismiss(event) {
    const id = event.params.widget
    const task = this.taskType()
    if (!task) return
    this.setFor(this.dismissals, task).add(id)
    this.setFor(this.pins, task).delete(id)
    this.morph(this.goal, { push: false, focus: () => this.dockChip(id)?.focus({ preventScroll: true }) })
  }

  // A step in the step navigation: scroll to its heading and focus it.
  goToStep(event) {
    const heading = this.gridTarget.querySelector(`#step-${event.params.step}`)
    if (!heading) return
    const reduced = window.matchMedia("(prefers-reduced-motion: reduce)").matches
    heading.scrollIntoView({ behavior: reduced ? "auto" : "smooth", block: "start" })
    heading.focus({ preventScroll: true })
    this.setCurrentStep(event.params.step)
  }

  onKeydown(event) {
    if (event.key === "Escape" && !event.defaultPrevented && this.goal) this.returnToDashboard()
  }

  // Back and forward buttons: show whatever goal the URL now names.
  followUrl() {
    const goal = new URLSearchParams(window.location.search).get("goal")
    this.morph(goal in this.goalsValue ? goal : null, { push: false })
  }

  // Crossing a breakpoint: a workspace is re-planned for the new viewport.
  // The full dashboard needs no new plan; its CSS adapts by itself.
  viewportChanged() {
    this.rememberViewport()
    this.measureBars()
    if (this.goal) this.morph(this.goal, { push: false, animate: false })
  }

  // ---- The morph ---------------------------------------------------------------

  // goal: a sample goal name, or null for the full dashboard.
  // push: add a history entry. animate: use a view transition if available.
  // focus: where focus should land once the new layout is in place.
  async morph(goal, { push = true, animate = true, focus = null } = {}) {
    const ticket = ++this.ticket
    this.setState("planning")

    let plan
    try {
      plan = await this.fetchPlan(goal)
    } catch (error) {
      if (ticket !== this.ticket) return
      // Fall back to the server-rendered page for that goal.
      window.location.assign(this.urlFor(goal))
      return
    }
    if (ticket !== this.ticket) return // a newer morph has started

    if (push) this.pushHistory(goal)
    const update = () => {
      this.applyPlan(plan, goal)
      focus?.()
    }

    if (animate && document.startViewTransition) {
      this.setState("moving")
      try {
        await document.startViewTransition(update).finished
      } catch (error) {
        // A newer transition skipped this one; the DOM is already updated.
      }
    } else {
      update()
    }
    if (ticket !== this.ticket) return

    // Only now, with the move finished, reload widget data for the goal.
    this.setState("loading")
    await this.refreshFrames(plan, goal)
    if (ticket === this.ticket) this.setState("idle")
  }

  async fetchPlan(goal) {
    const intent = goal ? this.goalsValue[goal].intent : null
    const task = intent?.task_type
    const response = await fetch(this.urlValue, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify({
        intent,
        // The full dashboard is always the desktop plan; CSS adapts it.
        viewport: goal ? this.viewport() : "desktop",
        pinned: [...(this.pins[task] || [])],
        dismissed: [...(this.dismissals[task] || [])],
      }),
    })
    if (!response.ok) throw new Error(`POST ${this.urlValue} answered ${response.status}`)
    return response.json()
  }

  // Copies a plan onto the page. Runs inside the view transition, so the
  // browser snapshots the page before and after this function.
  applyPlan(plan, goal) {
    const workspace = Boolean(plan.intent)
    const goalChanged = goal !== this.goal
    this.goal = goal
    this.plan = plan

    const grid = this.gridTarget
    const mode = workspace ? "intent" : "dashboard"
    this.element.dataset.mode = mode
    grid.dataset.mode = mode
    grid.dataset.goal = goal || ""
    grid.dataset.viewport = plan.viewport
    grid.dataset.density = plan.density
    if (workspace) {
      grid.style.setProperty("--columns", plan.columns)
      grid.style.gridTemplateRows = this.templateRows(plan)
    } else {
      grid.style.removeProperty("--columns")
      grid.style.gridTemplateRows = ""
    }

    // Build the new child order: each step's heading, then its widgets;
    // parked widgets last (hidden, but still in the page).
    const widgets = new Map([...grid.querySelectorAll(".widget")].map((el) => [el.dataset.widgetId, el]))
    const placements = new Map(plan.placements.map((placement) => [placement.widget_id, placement]))
    const children = []
    plan.steps.forEach((step, index) => {
      if (workspace) children.push(this.buildHeading(step, index + 1))
      step.widget_ids.forEach((id) => {
        this.place(widgets.get(id), placements.get(id), workspace)
        children.push(widgets.get(id))
      })
    })
    plan.parked.forEach((entry) => {
      this.park(widgets.get(entry.widget_id))
      children.push(widgets.get(entry.widget_id))
    })
    grid.querySelectorAll(".step-heading").forEach((heading) => heading.remove())
    this.reorder(grid, children)

    this.renderStepper(workspace ? plan.steps : [])
    this.renderDock(plan.parked, widgets)
    this.goalsTarget.hidden = workspace
    this.activeTarget.hidden = !workspace
    this.goalTextTarget.textContent = goal ? this.goalsValue[goal].label : ""
    if (workspace) this.returnTarget.removeAttribute("aria-current")
    else this.returnTarget.setAttribute("aria-current", "page")
    document.title = goal ? `${this.goalsValue[goal].label} · Morph` : "Morph · Payments operations"

    if (goalChanged) window.scrollTo(0, 0)
    this.measureBars()
    this.markCurrentStep()
    this.announce(plan, goal)
  }

  // A widget that is on the grid in this plan.
  place(widget, placement, workspace) {
    widget.hidden = false
    widget.dataset.size = placement.size
    widget.dataset.step = placement.step
    widget.style.setProperty("--cs", placement.col_span)
    widget.style.setProperty("--rs", placement.row_span)
    if (workspace) {
      widget.style.setProperty("--col", placement.col)
      widget.style.setProperty("--row", placement.row)
    } else {
      // The full dashboard lets the grid place widgets itself.
      widget.style.removeProperty("--col")
      widget.style.removeProperty("--row")
    }
    widget.style.viewTransitionName = `widget-${widget.dataset.widgetId}`
  }

  // A widget that is in the dock in this plan. Its transition name moves to
  // its dock chip, which is what makes it visibly shrink into the dock.
  park(widget) {
    widget.hidden = true
    widget.dataset.step = ""
    widget.style.viewTransitionName = "none"
  }

  // Puts the grid's children in the given order, moving as few as possible.
  reorder(grid, children) {
    let cursor = grid.firstElementChild
    children.forEach((child) => {
      if (child === cursor) cursor = cursor.nextElementSibling
      else grid.insertBefore(child, cursor)
    })
  }

  // Heading rows take their natural height; every other row is one unit.
  // Mirrors DashboardHelper#grid_style on the server.
  templateRows(plan) {
    const headingRows = new Set(plan.steps.map((step) => step.row))
    return Array.from({ length: plan.rows }, (_, i) => (headingRows.has(i + 1) ? "auto" : "var(--row-h)")).join(" ")
  }

  buildHeading(step, number) {
    const heading = this.headingTemplateTarget.content.firstElementChild.cloneNode(true)
    heading.id = `step-${step.key}`
    heading.dataset.step = step.key
    heading.style.setProperty("--row", step.row)
    heading.style.viewTransitionName = `step-${step.key}`
    heading.querySelector(".step-number").textContent = number
    heading.querySelector(".step-title").textContent = step.title
    return heading
  }

  renderStepper(steps) {
    this.stepperTarget.replaceChildren(...steps.map((step, index) => {
      const item = this.stepTemplateTarget.content.firstElementChild.cloneNode(true)
      const button = item.querySelector("button")
      button.dataset.morphStepParam = step.key
      button.dataset.step = step.key
      button.querySelector(".step-number").textContent = index + 1
      button.querySelector(".step-title").textContent = step.title
      return item
    }))
  }

  renderDock(parked, widgets) {
    this.dockListTarget.replaceChildren(...parked.map((entry) => {
      const id = entry.widget_id
      const item = this.chipTemplateTarget.content.firstElementChild.cloneNode(true)
      const chip = item.querySelector(".dock-chip")
      const reason = item.querySelector(".dock-reason")
      chip.dataset.morphWidgetParam = id
      chip.dataset.widgetId = id
      chip.setAttribute("aria-describedby", `dock-reason-${id}`)
      chip.style.viewTransitionName = `widget-${id}`
      chip.querySelector(".dock-chip-label").textContent = widgets.get(id).querySelector(".widget-title").textContent
      reason.id = `dock-reason-${id}`
      reason.textContent = entry.reason
      return item
    }))
    this.dockCountTarget.textContent = parked.length
    this.dockTarget.hidden = parked.length === 0
    // On a phone the dock starts folded, so it does not cover the content.
    this.dockTarget.open = this.plan.viewport !== "phone"
  }

  // Reloads the Turbo Frame of every placed widget whose content was loaded
  // for a different goal. The widget's box does not change, so nothing jumps.
  refreshFrames(plan, goal) {
    const key = goal || "dashboard"
    const loads = plan.placements.map((placement) => {
      const frame = this.widget(placement.widget_id)?.querySelector("turbo-frame")
      if (!frame || frame.dataset.context === key) return null
      const url = new URL(this.widgetUrlValue.replace("__ID__", placement.widget_id), window.location.origin)
      if (goal) url.searchParams.set("goal", goal)
      return new Promise((resolve) => {
        const timer = setTimeout(resolve, FRAME_TIMEOUT_MS)
        frame.addEventListener("turbo:frame-load", () => {
          frame.dataset.context = key
          clearTimeout(timer)
          resolve()
        }, { once: true })
        frame.src = url.pathname + url.search
      })
    })
    return Promise.all(loads)
  }

  // ---- Small helpers -------------------------------------------------------------

  viewport() {
    if (PHONE.matches) return "phone"
    return TABLET.matches ? "tablet" : "desktop"
  }

  // The server reads this cookie to plan a reloaded goal for the right viewport.
  rememberViewport() {
    document.cookie = `morph_viewport=${this.viewport()}; path=/; max-age=31536000; samesite=lax`
  }

  taskType() {
    return this.goal ? this.goalsValue[this.goal].intent.task_type : null
  }

  setFor(store, task) {
    store[task] ||= new Set()
    return store[task]
  }

  widget(id) {
    return this.gridTarget.querySelector(`.widget[data-widget-id="${id}"]`)
  }

  dockChip(id) {
    return this.dockListTarget.querySelector(`.dock-chip[data-widget-id="${id}"]`)
  }

  urlFor(goal) {
    return goal ? `${window.location.pathname}?goal=${encodeURIComponent(goal)}` : window.location.pathname
  }

  pushHistory(goal) {
    window.history.pushState({ morph: true }, "", this.urlFor(goal))
  }

  isModifiedClick(event) {
    return event.metaKey || event.ctrlKey || event.shiftKey || event.altKey || event.button > 0
  }

  // planning -> moving -> loading -> idle. Specs wait for "idle".
  setState(state) {
    this.gridTarget.dataset.state = state
  }

  // The bar sticks below the header and step headings stop below the bar,
  // so both heights are published as CSS custom properties.
  measureBars() {
    const header = document.querySelector(".app-header")
    const sticky = header && getComputedStyle(header).position === "sticky"
    const root = document.documentElement.style
    root.setProperty("--header-h", `${sticky ? header.offsetHeight : 0}px`)
    root.setProperty("--bar-h", `${this.barTarget.offsetHeight}px`)
  }

  // Highlights the step whose heading was last scrolled past.
  markCurrentStep() {
    const headings = [...this.gridTarget.querySelectorAll(".step-heading")]
    if (headings.length === 0) return
    const line = this.barTarget.getBoundingClientRect().bottom + 32
    const passed = headings.filter((heading) => heading.getBoundingClientRect().top <= line)
    this.setCurrentStep((passed.at(-1) || headings[0]).dataset.step)
  }

  setCurrentStep(key) {
    this.stepperTarget.querySelectorAll("button").forEach((button) => {
      if (button.dataset.step === key) button.setAttribute("aria-current", "step")
      else button.removeAttribute("aria-current")
    })
  }

  // Tells screen-reader users what just changed.
  announce(plan, goal) {
    this.statusTarget.textContent = goal
      ? `Layout changed for the goal: ${this.goalsValue[goal].label}. ${plan.steps.length} steps, ${plan.placements.length} widgets shown, ${plan.parked.length} in the dock.`
      : "Back to the full dashboard."
  }
}
