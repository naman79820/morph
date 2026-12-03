import { Controller } from "@hotwired/stimulus"

// The morph renderer and the command bar. It decides nothing: it sends the
// typed goal to the server (POST /morph), where the intent engine and the
// layout planner run, and copies the returned LayoutPlan onto the page.
//
//   type a goal -> fetch plan -> startViewTransition(apply plan) -> reload widget data
//
// Applying a plan only changes where things are: each widget's grid
// position, spans, size variant and DOM order, the step headings, the step
// navigation and the dock. Because every widget (and every dock chip) has
// its own view-transition-name, the browser animates each one from its old
// box to its new one. Without the View Transitions API the same changes
// are applied at once.
//
// After a goal runs, what the engine understood is shown as editable
// tokens. Changing a token sends the edited intent back and re-plans.
//
// Pins (restored widgets) and dismissals are held in memory per task type
// and sent with each request; a later task stores them on the server.

const PHONE = window.matchMedia("(max-width: 640px)")
const TABLET = window.matchMedia("(max-width: 1100px)")
const FRAME_TIMEOUT_MS = 5000
const PENDING_AFTER_MS = 250 // rules answer faster than this; a model call does not
const RECENT_KEY = "morph.recentGoals"
const RECENT_LIMIT = 10

const TASK_LABELS = { investigate: "Investigate", report: "Report", resolve: "Resolve", compare: "Compare", monitor: "Monitor" }
const TIME_LABELS = { today: "Today", last_hour: "Last hour", yesterday: "Yesterday", last_7d: "Last 7 days", custom: "Custom range" }
const ENTITY_TOKENS = [
  { kind: "banks", label: "Bank", any: "Any bank" },
  { kind: "merchants", label: "Merchant", any: "Any merchant" },
  { kind: "payment_methods", label: "Method", any: "Any method" },
  { kind: "failure_reasons", label: "Reason", any: "Any reason" },
]

export default class extends Controller {
  static targets = ["bar", "return", "form", "input", "pending", "message", "goals", "active", "understanding",
                    "stepper", "grid", "dock", "dockList", "dockCount", "status",
                    "headingTemplate", "stepTemplate", "chipTemplate"]
  static values = { goal: String, plan: Object, engine: Object, contextKey: String, options: Object, url: String, widgetUrl: String }

  connect() {
    this.goal = this.goalValue || null // the goal text behind the layout on screen, or null on the dashboard
    this.plan = this.planValue         // the plan currently on screen
    this.engine = this.engineValue     // how the goal was understood (tier, confidence, message)
    this.pins = {}                     // task type -> Set of widget ids
    this.dismissals = {}               // task type -> Set of widget ids
    this.ticket = 0                    // increases with every morph; a stale response is dropped
    this.recentIndex = -1              // position while stepping through recent goals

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
    this.renderUnderstanding()
    this.measureBars()
    this.markCurrentStep()
    // The server planned for the viewport in the cookie. If that was wrong
    // (first visit on a phone, say), correct it straight away, unanimated.
    if (this.goal && this.plan.viewport !== this.viewport()) this.morph({ intent: this.plan.intent }, { push: false, animate: false })
  }

  disconnect() {
    this.listeners.forEach(([target, type, handler, options]) => target.removeEventListener(type, handler, options))
  }

  // ---- Actions -----------------------------------------------------------------

  // The command bar's form. Without JavaScript it is a plain GET form.
  submitGoal(event) {
    event.preventDefault()
    const goal = this.inputTarget.value.trim()
    if (!goal) return
    this.rememberGoal(goal)
    this.morph({ goal })
  }

  // A suggested goal. It is a real link, so it still works without
  // JavaScript, and it goes through the same engine as typed text.
  choose(event) {
    if (this.isModifiedClick(event)) return
    event.preventDefault()
    const goal = event.params.goal
    this.inputTarget.value = goal
    this.rememberGoal(goal)
    this.morph({ goal }, { focus: () => this.inputTarget.focus({ preventScroll: true }) })
  }

  // Up and Down in the command bar step through recent goals.
  recallGoal(event) {
    if (event.key !== "ArrowUp" && event.key !== "ArrowDown") return
    const recent = this.recentGoals()
    if (recent.length === 0) return
    event.preventDefault()
    const step = event.key === "ArrowUp" ? 1 : -1
    this.recentIndex = Math.max(-1, Math.min(recent.length - 1, this.recentIndex + step))
    this.inputTarget.value = this.recentIndex === -1 ? "" : recent[this.recentIndex]
  }

  returnToDashboard(event) {
    if (event && this.isModifiedClick(event)) return
    event?.preventDefault()
    if (!this.goal) return
    this.morph(null, { focus: () => this.inputTarget.focus({ preventScroll: true }) })
  }

  // A dock chip: bring the widget back by pinning it for this task type.
  restore(event) {
    const id = event.params.widget
    const task = this.taskType()
    if (!task) return
    this.setFor(this.pins, task).add(id)
    this.setFor(this.dismissals, task).delete(id)
    this.morph({ intent: this.plan.intent }, { push: false, focus: () => this.widget(id)?.focus({ preventScroll: true }) })
  }

  // A widget's dismiss button: park it for this task type.
  dismiss(event) {
    const id = event.params.widget
    const task = this.taskType()
    if (!task) return
    this.setFor(this.dismissals, task).add(id)
    this.setFor(this.pins, task).delete(id)
    this.morph({ intent: this.plan.intent }, { push: false, focus: () => this.dockChip(id)?.focus({ preventScroll: true }) })
  }

  // A token was changed: rebuild the intent from the tokens and re-plan.
  editToken(event) {
    const read = (name) => this.understandingTarget.querySelector(`[data-token="${name}"]`)?.value
    const entities = { ...this.plan.intent.entities }
    ENTITY_TOKENS.forEach(({ kind }) => {
      const selects = [...this.understandingTarget.querySelectorAll(`[data-token="${kind}"]`)]
      if (selects.length > 0) entities[kind] = [...new Set(selects.map((select) => select.value).filter(Boolean))]
    })
    const intent = {
      ...this.plan.intent,
      task_type: read("task_type"),
      time_range: { preset: read("time_range"), from: null, to: null },
      entities,
    }
    const edited = event.target.dataset.token
    this.morph({ intent, edited: true }, {
      push: false,
      focus: () => this.understandingTarget.querySelector(`[data-token="${edited}"]`)?.focus({ preventScroll: true }),
    })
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
    // Ctrl+K or Cmd+K opens the command bar from anywhere.
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
      event.preventDefault()
      this.inputTarget.focus()
      this.inputTarget.select()
    } else if (event.key === "Escape" && !event.defaultPrevented && this.goal) {
      this.returnToDashboard()
    }
  }

  // Back and forward buttons: show whatever goal the URL now names.
  followUrl() {
    const goal = new URLSearchParams(window.location.search).get("goal")
    this.inputTarget.value = goal || ""
    this.morph(goal ? { goal } : null, { push: false })
  }

  // Crossing a breakpoint: a workspace is re-planned for the new viewport.
  // The full dashboard needs no new plan; its CSS adapts by itself.
  viewportChanged() {
    this.rememberViewport()
    this.measureBars()
    if (this.goal) this.morph({ intent: this.plan.intent }, { push: false, animate: false })
  }

  // ---- The morph ---------------------------------------------------------------

  // request: { goal: "typed text" } to run the intent engine,
  //          { intent: {...} } to re-plan an intent already understood
  //          (edited tokens, pins, dismissals, a new viewport),
  //          or null for the full dashboard.
  // push: add a history entry. animate: use a view transition if available.
  // focus: where focus should land once the new layout is in place.
  async morph(request, { push = true, animate = true, focus = null } = {}) {
    const ticket = ++this.ticket
    this.setState("planning")
    // Only a slow answer (a language-model call) gets a pending message.
    const pending = setTimeout(() => { this.pendingTarget.hidden = false }, PENDING_AFTER_MS)

    let answer
    try {
      answer = await this.fetchPlan(request)
    } catch (error) {
      if (ticket !== this.ticket) return
      // Fall back to the server-rendered page for that goal.
      window.location.assign(this.urlFor(request?.goal || this.goal))
      return
    } finally {
      clearTimeout(pending)
      if (ticket === this.ticket) this.pendingTarget.hidden = true
    }
    if (ticket !== this.ticket) return // a newer morph has started

    // Not understood at all: keep the layout on screen and say so.
    if (answer.engine?.tier === "none") {
      this.showMessage(answer.engine.message)
      this.setState("idle")
      return
    }

    // The goal text behind this layout: new text, the same text (edits,
    // pins), or none (the dashboard).
    const goal = request === null ? null : (request.goal || this.goal)
    // Re-planning an intent that was not edited keeps its "understood by" label.
    if (request?.intent && !request.edited) answer.engine = this.engine
    if (push) this.pushHistory(goal)
    const update = () => {
      this.applyPlan(answer, goal)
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
    await this.refreshFrames(answer)
    if (ticket === this.ticket) this.setState("idle")
  }

  async fetchPlan(request) {
    // The full dashboard is always the desktop plan; CSS adapts it.
    const body = { viewport: request ? this.viewport() : "desktop" }
    if (request?.intent) {
      const task = request.intent.task_type
      body.intent = request.intent
      body.pinned = [...(this.pins[task] || [])]
      body.dismissed = [...(this.dismissals[task] || [])]
    } else if (request?.goal) {
      body.goal = request.goal
    }
    const response = await fetch(this.urlValue, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify(body),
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
    this.engine = plan.engine || {}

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
    this.renderUnderstanding()
    this.showMessage(this.engine.message)
    this.goalsTarget.hidden = workspace
    this.activeTarget.hidden = !workspace
    if (!workspace) this.inputTarget.value = ""
    if (workspace) this.returnTarget.removeAttribute("aria-current")
    else this.returnTarget.setAttribute("aria-current", "page")
    document.title = goal ? `${goal} · Morph` : "Morph · Payments operations"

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

  // ---- What was understood ---------------------------------------------------------

  // Shows the intent as editable tokens (task, time range, and one select
  // per named entity), with the tier that answered and its confidence.
  renderUnderstanding() {
    const intent = this.plan.intent
    if (!intent) {
      this.understandingTarget.replaceChildren()
      return
    }
    const tokens = [
      this.selectToken("task_type", "Task", TASK_LABELS, intent.task_type),
      this.selectToken("time_range", "Time", TIME_LABELS, intent.time_range.preset),
    ]
    ENTITY_TOKENS.forEach(({ kind, label, any }) => {
      const options = Object.fromEntries((this.optionsValue[kind] || []).map((option) => [option.code, option.label]))
      const codes = intent.entities[kind] || []
      // Banks and merchants always get a token, so one can be added.
      const shown = codes.length > 0 ? codes : (kind === "banks" || kind === "merchants" ? [""] : [])
      shown.forEach((code) => tokens.push(this.selectToken(kind, label, { "": any, ...options }, code)))
    })
    ;(intent.entities.transaction_refs || []).forEach((reference) => {
      const token = document.createElement("span")
      token.className = "token token-fixed"
      token.textContent = `Payment ${reference}`
      tokens.push(token)
    })
    tokens.push(this.tierBadge())
    this.understandingTarget.replaceChildren(...tokens)
  }

  selectToken(name, label, options, value) {
    const token = document.createElement("label")
    token.className = "token"
    const caption = document.createElement("span")
    caption.className = "token-label"
    caption.textContent = label
    const select = document.createElement("select")
    select.dataset.token = name
    select.dataset.action = "change->morph#editToken"
    Object.entries(options).forEach(([code, text]) => {
      // "Custom range" is only offered when it is already the value.
      if (code === "custom" && value !== "custom") return
      select.add(new Option(text, code, false, code === value))
    })
    token.append(caption, select)
    return token
  }

  // Which tier understood the goal, and how sure it was. Truthful: it
  // repeats what the server reported.
  tierBadge() {
    const badge = document.createElement("span")
    badge.className = "tier-badge"
    badge.dataset.tier = this.engine.tier || ""
    const sure = typeof this.engine.confidence === "number" && this.engine.tier !== "edited"
      ? ` · ${Math.round(this.engine.confidence * 100)}% sure` : ""
    const remembered = this.engine.cached ? ", remembered answer" : ""
    badge.textContent = `Understood by: ${this.engine.label || "the server"}${remembered}${sure}`
    return badge
  }

  showMessage(message) {
    this.messageTarget.textContent = message || ""
    this.messageTarget.hidden = !message
    this.measureBars()
  }

  // ---- Recent goals --------------------------------------------------------------

  recentGoals() {
    try {
      return JSON.parse(window.localStorage.getItem(RECENT_KEY)) || []
    } catch (error) {
      return []
    }
  }

  rememberGoal(goal) {
    this.recentIndex = -1
    const recent = [goal, ...this.recentGoals().filter((other) => other !== goal)].slice(0, RECENT_LIMIT)
    try {
      window.localStorage.setItem(RECENT_KEY, JSON.stringify(recent))
    } catch (error) {
      // Private browsing: recent goals simply are not kept.
    }
  }

  // ---- Widget data -----------------------------------------------------------------

  // Reloads the Turbo Frame of every placed widget whose content was loaded
  // for different entities or a different time range. The widget's box does
  // not change, so nothing jumps.
  refreshFrames(plan) {
    const key = plan.context_key
    const loads = plan.placements.map((placement) => {
      const frame = this.widget(placement.widget_id)?.querySelector("turbo-frame")
      if (!frame || frame.dataset.context === key) return null
      const url = new URL(this.widgetUrlValue.replace("__ID__", placement.widget_id), window.location.origin)
      if (plan.intent) url.searchParams.set("intent", JSON.stringify(plan.intent))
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
    return this.plan.intent ? this.plan.intent.task_type : null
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
      ? `Layout changed for the goal: ${goal}. ${plan.steps.length} steps, ${plan.placements.length} widgets shown, ${plan.parked.length} in the dock.`
      : "Back to the full dashboard."
  }
}
