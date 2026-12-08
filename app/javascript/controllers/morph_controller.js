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
// Feedback (pin, dismiss, restore, token edits, dwell time) is sent to the
// server, which stores it per visitor and uses it in every later plan. The
// inspector drawer ("Why this layout") shows the plan's own numbers.

// Viewport classes go by the width the grid really has, not the window's:
// with the inspector docked beside it, a wide window still gets the
// 6-column plan. The same numbers are in the stylesheet (@container page).
const PHONE_MAX = 640
const TABLET_MAX = 1100
// The inspector docks beside the layout only on windows wider than this.
const DOCK_INSPECTOR_ABOVE = 1100
// An alert never moves the page under the user's hands: wait for this
// long without typing, clicking or scrolling.
const ALERT_PAUSE_MS = 3000
// Profiles in which an alert must ask before changing the layout.
const ASK_FIRST_PROFILES = ["simplified", "reduced_motion"]
const TASK_ACTIVITY = { investigate: "investigating a problem", report: "preparing a report", resolve: "fixing something or handling refunds", compare: "comparing things", monitor: "keeping watch" }
const FRAME_TIMEOUT_MS = 5000
const PENDING_AFTER_MS = 250 // rules answer faster than this; a model call does not
const RECENT_KEY = "morph.recentGoals"
const RECENT_LIMIT = 10

// Dwell time: a widget's clock runs only while it is at least half on
// screen, the tab is visible and the user has been active recently, and it
// stops at a cap, so an idle tab teaches nothing.
const DWELL_VISIBLE_SHARE = 0.5
const DWELL_IDLE_AFTER_MS = 30000
const DWELL_MAX_SECONDS = 60
const URGENCY_LABELS = { low: "Low", normal: "Normal", high: "High" }

// The choreography of a morph, in milliseconds. The whole sequence stays
// under about 900 ms; any one widget travels for TRAVEL_MS.
const TRAVEL_MS = 400         // one widget, from where it was to where it lands
const STEP_STAGGER_MS = 40    // each step leaves this much after the one before
const WIDGET_STAGGER_MS = 15  // and each widget within a step this much after its neighbour
const MAX_STAGGER_MS = 160
const DOCK_MS = 340           // a parked widget flying into its dock chip (or back out)
const ENTER_MS = 240          // something new appearing in place
const UNCOVER_MS = 300        // charts being revealed once widgets have landed (matches the stylesheet)
const COUNT_MS = 300          // a big figure counting up to its value
const TRAVEL_EASING = "cubic-bezier(0.22, 0.9, 0.24, 1)"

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
                    "stepper", "grid", "dock", "dockList", "dockCount", "status", "inspector", "inspectorBody",
                    "pager", "pagerText", "pagerCount", "pagerBar", "previous", "errorTemplate", "next", "barToggle", "barToggleText",
                    "alertBanner", "alertText", "alertNow", "alertLater", "alertUndo", "alertClose",
                    "suggestion", "suggestionText",
                    "headingTemplate", "stepTemplate", "chipTemplate", "recentTemplate",
                    "sidebar", "menuButton", "railToggle", "command", "barSlot", "heroSlot", "hero", "scene", "sceneToggle",
                    "pageTitle", "recentList", "recentHint", "libraryBadge", "librarySlot", "phoneLibrarySlot"]
  static values = { goal: String, plan: Object, engine: Object, contextKey: String, options: Object, areas: Object,
                    url: String, widgetUrl: String, feedbackUrl: String, dwellUrl: String, alertUrl: String }

  connect() {
    this.goal = this.goalValue || null // the goal text behind the layout on screen, or null on the dashboard
    this.plan = this.planValue         // the plan currently on screen
    this.engine = this.engineValue     // how the goal was understood (tier, confidence, message)
    this.previousPlan = null           // the plan before this one, for "what changed"
    this.ticket = 0                    // increases with every morph; a stale response is dropped
    this.currentStep = this.plan.steps[0]?.key // the step on screen in a stepped flow
    this.viewportClass = this.viewport()
    this.declinedSuggestions = new Set() // task types the user said no to
    this.flights = []                    // snapshot animations of the morph in progress
    this.rememberFigures()

    this.listeners = [
      // Turbo Drive is switched off (see application.js), so the history
      // entries pushed here are ours alone to follow.
      [window, "popstate", () => this.followUrl()],
      [document, "keydown", (event) => this.onKeydown(event)],
      [window, "scroll", () => this.markCurrentStep(), { passive: true }],
      [window, "resize", () => this.measureBars()],
      [window, "morph:profile", () => this.profileChanged()],
      [this.gridTarget, "turbo:frame-load", (event) => this.frameLoaded(event)],
      [this.gridTarget, "turbo:frame-missing", (event) => this.frameFailed(event)],
      // An error answer with no page in it (a bare 404 or 500) raises no
      // frame-missing event, so the response itself is checked too.
      [this.gridTarget, "turbo:before-fetch-response", (event) => { if (!event.detail.fetchResponse.succeeded) this.frameFailed(event) }],
      [this.gridTarget, "turbo:fetch-request-error", (event) => this.frameFailed(event)],
      [document.documentElement, "click", (event) => this.clickThrough(event), true],
      [document, "keydown", () => this.noteActivity(), { passive: true }],
      [document, "input", () => this.noteActivity(), { passive: true }],
      // Dwell time: note activity, and report before the page goes away.
      [document, "pointermove", () => this.noteActivity(), { passive: true }],
      [document, "pointerdown", () => this.noteActivity(), { passive: true }],
      [window, "scroll", () => this.noteActivity(), { passive: true }],
      [document, "visibilitychange", () => { if (document.visibilityState === "hidden") this.flushDwell() }],
      // The hero scene does not run where nobody can see it.
      [document, "visibilitychange", () => this.sceneTarget.toggleAttribute("data-tab-hidden", document.hidden)],
      [window, "pagehide", () => this.flushDwell()],
    ]
    this.listeners.forEach(([target, type, handler, options]) => target.addEventListener(type, handler, options))
    this.startDwellTracking()
    // Re-plan when the space for the grid crosses a breakpoint (the window
    // was resized, or the inspector was docked or closed).
    this.sizeObserver = new ResizeObserver(() => {
      if (this.viewport() !== this.viewportClass) this.viewportChanged()
    })
    this.sizeObserver.observe(this.gridTarget)
    this.sceneObserver = new IntersectionObserver(([entry]) => this.sceneTarget.toggleAttribute("data-offscreen", !entry.isIntersecting))
    this.sceneObserver.observe(this.sceneTarget)
    // Below this width the sidebar is always an icon rail (see the layout).
    this.narrow = window.matchMedia("(max-width: 1399px)")
    this.narrow.addEventListener("change", () => this.setRail(this.narrow.matches || this.railChoice() === "collapsed"))
    this.setRail(document.documentElement.dataset.rail === "collapsed")
    // Where the sidebar is a drawer, the widget library is one along the bottom.
    this.drawer = window.matchMedia("(max-width: 899px)")
    this.drawer.addEventListener("change", () => this.placeLibrary())
    this.placeLibrary()
    this.renderRecent()
    document.documentElement.dataset.motion = this.plan.motion

    this.rememberViewport()
    if (this.goal) this.collapseHero() // a goal opened by its link counts as a first goal too
    this.renderUnderstanding()
    this.measureBars()
    this.markCurrentStep()
    // The server planned for the viewport in the cookie. If that was wrong
    // (first visit on a phone, say), correct it straight away, unanimated.
    if (this.goal && this.plan.viewport !== this.viewport()) this.morph({ intent: this.plan.intent }, { push: false, animate: false })
  }

  disconnect() {
    this.settle()
    this.sizeObserver?.disconnect()
    this.sceneObserver?.disconnect()
    clearInterval(this.alertTimer)
    this.flushDwell()
    clearInterval(this.dwellTimer)
    this.dwellObserver?.disconnect()
    this.listeners.forEach(([target, type, handler, options]) => target.removeEventListener(type, handler, options))
  }

  // ---- Actions -----------------------------------------------------------------

  // The command bar's form. Without JavaScript it is a plain GET form.
  submitGoal(event) {
    event.preventDefault()
    const goal = this.inputTarget.value.trim()
    if (!goal) return
    this.rememberGoal(goal)
    this.morph({ goal }, { focus: () => this.focusFirstStep() })
  }

  // A suggested goal. It is a real link, so it still works without
  // JavaScript, and it goes through the same engine as typed text.
  choose(event) {
    if (this.isModifiedClick(event)) return
    event.preventDefault()
    const goal = event.params.goal
    this.inputTarget.value = goal
    this.rememberGoal(goal)
    this.morph({ goal }, { focus: () => this.focusFirstStep() })
  }

  returnToDashboard(event) {
    if (event && this.isModifiedClick(event)) return
    event?.preventDefault()
    this.closeMenu()
    if (!this.goal) return
    this.morph(null, { focus: () => this.inputTarget.focus({ preventScroll: true }) })
  }

  // A widget library entry: bring the widget back. The server stores it as
  // a pin for this task type (or for the dashboard), then plans again.
  restore(event) {
    const id = event.params.widget
    this.giveFeedback("restore", id, () => this.widget(id)?.focus({ preventScroll: true }))
  }

  // A widget's dismiss button: park it for this task type.
  dismiss(event) {
    const id = event.params.widget
    this.giveFeedback("dismiss", id, () => this.dockChip(id)?.focus({ preventScroll: true }))
  }

  // A widget's pin button: keep it (or stop keeping it) for this task type.
  togglePin(event) {
    const id = event.params.widget
    const pinned = event.currentTarget.getAttribute("aria-pressed") === "true"
    this.giveFeedback(pinned ? "unpin" : "pin", id, () => this.widget(id)?.querySelector(".widget-pin")?.focus({ preventScroll: true }))
  }

  // Stores one piece of feedback, then re-plans with it.
  // On the dashboard it is stored for the dashboard itself.
  async giveFeedback(action, widgetId, focus) {
    const task = this.taskType() || "dashboard"
    const stored = await this.sendJson(this.feedbackUrlValue, "POST", { feedback_action: action, task_type: task, widget_id: widgetId, goal: this.goal })
    if (!stored.ok) return
    await this.replan({ focus })
    if (stored.data?.suggestion) this.offerSuggestion(stored.data.suggestion.task_type)
  }

  // Plans the same layout again: the goal on screen, or the dashboard.
  replan(options = {}) {
    return this.morph(this.plan.intent ? { intent: this.plan.intent } : null, { push: false, ...options })
  }

  // "Reset what Morph has learned": asks first, then forgets everything
  // stored for this visitor and plans the current goal afresh.
  async resetLearning() {
    if (!window.confirm("Reset what Morph has learned? This clears your pins, dismissals and learned weights.")) return
    this.dwellSeconds = {} // unsent dwell time is forgotten too
    const cleared = await this.send(this.feedbackUrlValue, "DELETE")
    if (!cleared) return
    this.announceText("Morph has forgotten your pins, dismissals and learned weights.")
    this.replan()
  }

  // ---- The inspector: "Why this layout" ---------------------------------------------

  // On a wide window the inspector docks beside the layout and stays open
  // while you work, so pinning or dismissing a widget updates its scores
  // live. The layout is re-planned for the space left (the size observer
  // sees the grid shrink). On narrower windows it is a modal drawer.
  openInspector() {
    this.renderInspector()
    if (this.inspectorTarget.open) return
    if (window.innerWidth > DOCK_INSPECTOR_ABOVE) {
      this.element.dataset.inspector = "docked"
      this.setRail(true) // the docked panel needs the room the sidebar's labels take
      this.inspectorTarget.show()
    } else {
      this.inspectorTarget.showModal()
    }
  }

  closeInspector() {
    if (this.element.dataset.inspector) this.setRail(this.narrow.matches || this.railChoice() === "collapsed")
    delete this.element.dataset.inspector
    this.inspectorTarget.close()
  }

  toggleInspector() {
    if (this.inspectorTarget.open) this.closeInspector()
    else this.openInspector()
  }

  // ---- Alerts: a morph the user did not ask for ---------------------------------------

  // The "Simulate alert" button. The alert is announced at once; the
  // layout changes only when the user pauses, or says so. In profiles that
  // ask first it never changes by itself.
  async simulateAlert() {
    const response = await this.sendJson(this.alertUrlValue, "POST")
    if (!response.ok || !response.data?.intent) return
    this.pendingAlert = response.data
    this.undoRequest = null
    const asks = ASK_FIRST_PROFILES.includes(document.documentElement.dataset.profile)
    this.alertTextTarget.textContent = asks
      ? `${response.data.alert.title}. Switch to an investigation layout?`
      : `${response.data.alert.title}. The layout will switch to an investigation when you pause.`
    this.showAlertButtons({ now: true, later: true })
    this.alertBannerTarget.hidden = false
    this.measureBars()
    clearInterval(this.alertTimer)
    if (!asks) this.alertTimer = setInterval(() => { if (this.userPaused()) this.acceptAlert() }, 250)
  }

  // True when the user is not typing and has not acted for a few seconds.
  userPaused() {
    const typing = ["INPUT", "TEXTAREA", "SELECT"].includes(document.activeElement?.tagName) &&
                   Date.now() - this.lastActivity < ALERT_PAUSE_MS
    return !typing && Date.now() - this.lastActivity >= ALERT_PAUSE_MS
  }

  acceptAlert() {
    clearInterval(this.alertTimer)
    if (!this.pendingAlert) return
    const alert = this.pendingAlert
    this.pendingAlert = null
    // What to go back to: the goal that was on screen, or the dashboard.
    this.undoRequest = this.plan.intent ? { intent: this.plan.intent, engine: this.engine, goal: this.goal } : null
    this.undoAvailable = true
    this.alertTextTarget.textContent = `${alert.alert.title}. The layout changed to investigate it.`
    this.showAlertButtons({ undo: true, close: true })
    this.morph({ intent: alert.intent, goal: alert.intent.goal_text, relabel: true }, {
      push: false, focus: () => this.alertUndoTarget.focus({ preventScroll: true }),
    })
  }

  declineAlert() {
    clearInterval(this.alertTimer)
    this.pendingAlert = null
    this.closeAlert()
  }

  // Undo: back to exactly the layout that was there before the alert.
  undoAlert() {
    if (!this.undoAvailable) return
    this.undoAvailable = false
    const back = this.undoRequest
    this.closeAlert()
    if (back) {
      this.inputTarget.value = back.goal || ""
      this.morph({ intent: back.intent, goal: back.goal, keepEngine: back.engine }, { push: false, focus: () => this.inputTarget.focus({ preventScroll: true }) })
    } else {
      this.morph(null, { push: false, focus: () => this.inputTarget.focus({ preventScroll: true }) })
    }
  }

  closeAlert() {
    this.alertBannerTarget.hidden = true
    this.measureBars()
  }

  showAlertButtons({ now = false, later = false, undo = false, close = false }) {
    this.alertNowTarget.hidden = !now
    this.alertLaterTarget.hidden = !later
    this.alertUndoTarget.hidden = !undo
    this.alertCloseTarget.hidden = !close
  }

  // ---- A suggestion from recent activity -------------------------------------------------

  // The server noticed that recent actions point at another task. Offer
  // it; never switch without being asked.
  offerSuggestion(task) {
    if (!this.plan.intent || task === this.plan.intent.task_type || this.declinedSuggestions.has(task)) return
    this.suggestedTask = task
    const names = ["banks", "merchants"].flatMap((kind) => (this.plan.intent.entities[kind] || []).map((code) => this.optionLabel(kind, code)))
    const about = names.length > 0 ? ` at ${names.join(" and ")}` : ""
    this.suggestionTextTarget.textContent = `It looks like you are ${TASK_ACTIVITY[task]}${about}. Switch to a layout for that?`
    this.suggestionTarget.hidden = false
    this.measureBars()
  }

  acceptSuggestion() {
    const intent = { ...this.plan.intent, task_type: this.suggestedTask, source: "inferred", confidence: 0.6 }
    this.suggestionTarget.hidden = true
    this.morph({ intent, relabel: true }, { push: false, focus: () => this.focusFirstStep() })
  }

  declineSuggestion() {
    this.declinedSuggestions.add(this.suggestedTask)
    this.suggestionTarget.hidden = true
    this.measureBars()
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
    const before = edited === "time_range" ? this.plan.intent.time_range.preset : this.plan.intent[edited] ?? this.plan.intent.entities[edited]
    this.send(this.feedbackUrlValue, "POST", {
      feedback_action: "token_edit", task_type: intent.task_type, goal: this.goal,
      token: edited, from: [before].flat().join(","), to: event.target.value,
    })
    this.morph({ intent, edited: true }, {
      push: false,
      focus: () => this.understandingTarget.querySelector(`[data-token="${edited}"]`)?.focus({ preventScroll: true }),
    })
  }

  // Phones: the bar is one compact row; this opens and closes the rest
  // (the command bar, the tokens, the step navigation).
  toggleBar() {
    const open = this.element.dataset.bar !== "open"
    if (open) this.element.dataset.bar = "open"
    else delete this.element.dataset.bar
    this.barToggleTarget.setAttribute("aria-expanded", String(open))
    this.measureBars()
  }

  // ---- The shell: sidebar rail, drawer, command bar, hero ---------------------------

  // Wide windows: the sidebar collapses to a rail of icons and back. The
  // choice is remembered; a window too narrow for both is always a rail.
  toggleRail() {
    const collapsed = document.documentElement.dataset.rail !== "collapsed"
    // On a narrower window the expanded sidebar is a temporary overlay, so
    // only a wide window's choice is remembered.
    if (!this.narrow.matches) {
      try {
        window.localStorage.setItem("morph.rail", collapsed ? "collapsed" : "expanded")
      } catch (error) {
        // Private browsing: the choice lasts for this page only.
      }
    }
    this.setRail(collapsed)
    if (!collapsed && this.narrow.matches) this.sidebarTarget.querySelector(".side-command").focus()
  }

  // True while the sidebar is open over the page (narrower windows only).
  railFloating() {
    return this.narrow.matches && window.innerWidth >= 900 && document.documentElement.dataset.rail !== "collapsed"
  }

  railChoice() {
    try {
      return window.localStorage.getItem("morph.rail")
    } catch (error) {
      return null
    }
  }

  setRail(collapsed) {
    if (collapsed) document.documentElement.dataset.rail = "collapsed"
    else delete document.documentElement.dataset.rail
    this.railToggleTarget.setAttribute("aria-pressed", String(collapsed))
    this.railToggleTarget.querySelector(".side-text").textContent = collapsed ? "Expand sidebar" : "Collapse sidebar"
    // In the rail the library's entries sit invisibly on its icon: out of
    // reach of the keyboard and of assistive technology until it opens.
    this.librarySlotTarget.inert = collapsed
  }

  // Small screens: the sidebar is a drawer.
  openMenu() {
    document.documentElement.dataset.menu = "open"
    this.menuButtonTarget.setAttribute("aria-expanded", "true")
    this.sidebarTarget.querySelector(".menu-close").focus()
  }

  closeMenu() {
    // The same gesture closes the laptop overlay and the phone drawer.
    if (this.railFloating()) {
      this.setRail(true)
      this.railToggleTarget.focus({ preventScroll: true })
      return
    }
    if (document.documentElement.dataset.menu !== "open") return
    delete document.documentElement.dataset.menu
    this.menuButtonTarget.setAttribute("aria-expanded", "false")
    this.menuButtonTarget.focus({ preventScroll: true })
  }

  // The widget library is in the sidebar wherever the sidebar is on
  // screen, and a drawer along the bottom where the sidebar is a drawer.
  // Moving it keeps its chips (and their transition names) as they are.
  placeLibrary() {
    const slot = this.drawer.matches ? this.phoneLibrarySlotTarget : this.librarySlotTarget
    if (this.dockTarget.parentElement !== slot) slot.append(this.dockTarget)
    this.dockTarget.open = !this.drawer.matches // the drawer starts folded
  }

  // The library's icon in the collapsed rail: open the sidebar and the list.
  openLibrary() {
    if (this.drawer.matches) {
      this.dockTarget.open = true
      this.dockTarget.querySelector("summary").focus()
      return
    }
    this.setRail(false)
    this.dockTarget.open = true
    this.dockTarget.querySelector("summary").focus({ preventScroll: true })
  }

  // "State a goal" in the sidebar, and Ctrl+K from anywhere.
  focusGoal() {
    this.closeMenu()
    // On a phone the command bar is folded into the goal's compact bar.
    if (this.inputTarget.offsetParent === null && this.element.dataset.mode === "intent" && this.element.dataset.bar !== "open") this.toggleBar()
    this.inputTarget.focus()
    this.inputTarget.select()
  }

  // The hero scene's pause button.
  toggleScene() {
    const paused = this.sceneTarget.toggleAttribute("data-paused")
    this.sceneToggleTarget.setAttribute("aria-pressed", String(paused))
  }

  // True while the first-visit hero is on screen.
  heroShowing() {
    return !this.element.classList.contains("has-run") && this.heroTarget.offsetParent !== null
  }

  // The first goal has run: the hero gives way to the compact bar, for
  // this page and (through a cookie the server reads) for later visits.
  collapseHero() {
    document.cookie = "morph_hero=seen; path=/; max-age=31536000; samesite=lax"
    if (this.element.classList.contains("has-run")) return
    this.element.classList.add("has-run")
    this.barSlotTarget.append(this.commandTarget)
  }

  // "Replay the intro" in the About panel: back to the dashboard with the
  // hero open again. The cookie stays, so the next visit is compact.
  async replayIntro() {
    if (this.goal) await this.morph(null)
    this.element.classList.remove("has-run")
    this.heroSlotTarget.append(this.commandTarget)
    this.sceneTarget.removeAttribute("data-frozen")
    this.measureBars()
    window.scrollTo(0, 0)
    this.inputTarget.focus({ preventScroll: true })
  }

  // A step in the step navigation: scroll to its heading and focus it.
  goToStep(event) {
    this.closeMenu()
    this.moveToStep(event.params.step)
  }

  nextStep() {
    this.moveToStep(this.neighbourStep(1))
  }

  previousStep() {
    this.moveToStep(this.neighbourStep(-1))
  }

  // The step before or after the current one, or undefined at either end.
  neighbourStep(offset) {
    const keys = this.plan.steps.map((step) => step.key)
    return keys[keys.indexOf(this.currentStep) + offset]
  }

  // Brings a step to the user: in a stepped flow it replaces the step on
  // screen, otherwise the page scrolls to it. Focus moves to its heading.
  moveToStep(key) {
    if (!key || !this.plan.intent) return
    if (this.plan.flow === "stepped") {
      this.showStep(key)
      window.scrollTo(0, 0)
    }
    const heading = this.gridTarget.querySelector(`#step-${key}`)
    if (!heading) return
    if (this.plan.flow !== "stepped") {
      const calm = window.matchMedia("(prefers-reduced-motion: reduce)").matches || this.plan.motion === "none"
      heading.scrollIntoView({ behavior: calm ? "auto" : "smooth", block: "start" })
      // While the page is still scrolling there, the scroll tracker must
      // not move "the current step" back to wherever the page has got to.
      this.ignoreScrollUntil = Date.now() + 1000
    }
    heading.focus({ preventScroll: true })
    this.setCurrentStep(key)
    this.announceText(`Step ${this.plan.steps.findIndex((step) => step.key === key) + 1} of ${this.plan.steps.length}: ${heading.querySelector(".step-title").textContent}.`)
  }

  // In a stepped flow: put one step on screen and take the rest off.
  // The plan numbered each step's rows from 1 for exactly this.
  showStep(key) {
    this.currentStep = key
    const step = this.plan.steps.find((candidate) => candidate.key === key)
    this.gridTarget.querySelectorAll(".step-heading, .widget").forEach((element) => {
      element.toggleAttribute("data-off-step", element.dataset.step !== key && !element.hidden)
    })
    this.gridTarget.style.gridTemplateRows = this.rowsTemplate(step.rows, [1])
    const number = this.plan.steps.indexOf(step) + 1
    this.pagerCountTarget.textContent = `${number} of ${this.plan.steps.length}`
    this.pagerBarTarget.max = this.plan.steps.length
    this.pagerBarTarget.value = number
    this.previousTarget.disabled = number === 1
    this.nextTarget.disabled = number === this.plan.steps.length
    this.setCurrentStep(key)
  }

  focusFirstStep() {
    this.gridTarget.querySelector(".step-heading:not([data-off-step])")?.focus({ preventScroll: true })
  }

  onKeydown(event) {
    // Ctrl+K or Cmd+K opens the command bar from anywhere.
    if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "k") {
      event.preventDefault()
      this.focusGoal()
    } else if ((event.ctrlKey || event.metaKey) && event.key.toLowerCase() === "i") {
      // Ctrl+I or Cmd+I opens (or closes) "Why this layout".
      event.preventDefault()
      this.toggleInspector()
    } else if ((event.ctrlKey || event.metaKey) && event.key === ".") {
      // Ctrl+. and Ctrl+, step forward and back through the goal's steps.
      event.preventDefault()
      this.nextStep()
    } else if ((event.ctrlKey || event.metaKey) && event.key === ",") {
      event.preventDefault()
      this.previousStep()
    } else if (event.key === "Escape" && (document.documentElement.dataset.menu === "open" || this.railFloating())) {
      this.closeMenu() // the drawer or the sidebar overlay first; the goal stays
    } else if (event.key === "Escape" && !event.defaultPrevented) {
      // Escape closes the docked inspector if focus is in it; otherwise it
      // leaves the goal. (A modal drawer handles Escape itself.)
      if (this.inspectorTarget.open && this.inspectorTarget.contains(document.activeElement)) this.closeInspector()
      else if (this.goal && !this.inspectorTarget.matches(":modal")) this.returnToDashboard()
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
    this.viewportClass = this.viewport()
    this.rememberViewport()
    this.measureBars()
    if (this.plan.intent) this.morph({ intent: this.plan.intent }, { push: false, animate: false })
  }

  // The accessibility profile changed: it changes the plan (on the
  // dashboard too: some profiles keep a smaller overview), so plan again.
  profileChanged() {
    this.currentStep = null // a profile can reorder the steps: start again at the first
    this.replan()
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
      // The planner could not be reached or answered with an error: keep
      // the layout that is on screen, say so, and let the user try again.
      this.showMessage(error.problem || "Could not work out a layout just now. The layout on screen is unchanged; press Go to try again.")
      this.messageTarget.dataset.kind = "error"
      this.setState("idle")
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
    // A goal that was just typed, chosen or reached by back/forward is a
    // new run for dwell time; a re-plan of the same goal is not.
    if (request === null || request.goal) this.flushDwell({ newRun: true })
    // Re-planning an intent that was not edited keeps its "understood by" label.
    if (request?.keepEngine) answer.engine = request.keepEngine
    else if (request?.intent && !request.edited && !request.relabel) answer.engine = this.engine
    if (push) this.pushHistory(goal)
    const update = () => {
      this.applyPlan(answer, goal)
      focus?.()
    }

    // Whatever the last morph left running (landing effects, counting
    // figures) is finished off first, so nothing is left half-done.
    this.settle()
    const fresh = goal !== this.goal // a different goal, as opposed to a re-plan of the same one

    if (animate && document.startViewTransition) {
      this.setState("moving")
      // Motion is choreographed only when it is wanted: not in the
      // profiles that ask for none, and not against the system preference.
      const flight = answer.motion !== "none" && !window.matchMedia("(prefers-reduced-motion: reduce)").matches
      // On a first visit the hero hands over to the workspace in the same
      // shot: miniatures in its scene become the take-off points.
      this.handoff = flight && Boolean(answer.intent) && this.heroShowing()
      if (this.handoff) this.sceneTarget.setAttribute("data-frozen", "")
      const before = flight ? this.rects({ scene: this.handoff ? answer : null }) : null
      let moves = []
      if (flight) {
        document.documentElement.dataset.flight = ""
        this.nameSnapshots(before)
      }
      const transition = document.startViewTransition(() => {
        update()
        if (flight) {
          const after = this.rects()
          this.nameSnapshots(before, after)
          moves = this.choreograph(before, after, answer, fresh)
          this.startLanding(moves)
        }
      })
      this.transition = transition
      // The snapshots exist once the transition is ready; animate them then.
      transition.ready.then(() => this.fly(moves)).catch(() => {})
      try {
        await transition.finished
      } catch (error) {
        // A newer transition skipped this one; the DOM is already updated.
      }
      if (ticket === this.ticket) {
        this.transition = null
        this.land()
        delete document.documentElement.dataset.flight
        if (this.handoff) this.commandTarget.style.viewTransitionName = ""
        this.handoff = false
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
    const body = { viewport: request ? this.viewport() : "desktop", profile: document.documentElement.dataset.profile || "default" }
    if (request?.intent) {
      body.intent = request.intent
    } else if (request?.goal) {
      body.goal = request.goal
    }
    const response = await fetch(this.urlValue, {
      method: "POST",
      headers: { "Content-Type": "application/json", Accept: "application/json" },
      body: JSON.stringify(body),
    })
    if (!response.ok) {
      const failure = new Error(`POST ${this.urlValue} answered ${response.status}`)
      // 422 lists what was wrong with the request; 429 is the rate limit.
      const details = await response.json().catch(() => null)
      if (details?.errors?.length) failure.problem = `Could not plan that: ${details.errors.join("; ")}. The layout on screen is unchanged.`
      throw failure
    }
    return response.json()
  }

  // Copies a plan onto the page. Runs inside the view transition, so the
  // browser snapshots the page before and after this function.
  applyPlan(plan, goal) {
    const workspace = Boolean(plan.intent)
    const goalChanged = goal !== this.goal
    this.previousPlan = this.plan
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
    grid.dataset.flow = plan.flow
    document.documentElement.dataset.motion = plan.motion
    if (workspace) {
      grid.style.setProperty("--columns", plan.columns)
      grid.style.gridTemplateRows = this.rowsTemplate(plan.rows, plan.steps.map((step) => step.row))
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
      step.widget_ids.forEach((id, position) => {
        this.place(widgets.get(id), placements.get(id), workspace)
        widgets.get(id).toggleAttribute("data-lead", workspace && position === 0) // the step's main view
        children.push(widgets.get(id))
      })
    })
    plan.parked.forEach((entry) => {
      this.park(widgets.get(entry.widget_id))
      children.push(widgets.get(entry.widget_id))
    })
    grid.querySelectorAll(".step-heading").forEach((heading) => heading.remove())
    this.reorder(grid, children)

    // One step at a time, if the plan says so: stay on the step the user
    // was reading when the same goal is re-planned, else start at the first.
    const stepped = workspace && plan.flow === "stepped"
    const keys = plan.steps.map((step) => step.key)
    if (goalChanged || !keys.includes(this.currentStep)) this.currentStep = keys[0]
    this.pagerTarget.hidden = !stepped
    if (stepped) this.showStep(this.currentStep)
    else grid.querySelectorAll("[data-off-step]").forEach((element) => element.removeAttribute("data-off-step"))

    this.renderStepper(workspace ? plan.steps : [])
    this.renderDock(plan.parked, widgets)
    this.renderUnderstanding()
    this.barToggleTextTarget.textContent = goal || ""
    this.pageTitleTarget.firstChild.textContent = workspace ? "Workspace" : "Dashboard"
    if (workspace) this.collapseHero() // the first-visit hero has done its job
    // Cards that follow the goal's time range say which range that is.
    const range = TIME_LABELS[plan.intent?.time_range?.preset] || TIME_LABELS.today
    grid.querySelectorAll(".widget-range[data-follows-goal]").forEach((chip) => { chip.textContent = range })
    if (workspace && goalChanged) this.markUnderstood()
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
    if (this.inspectorTarget.open) this.renderInspector()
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
    // Heading level: under a step heading in a workspace, directly under
    // the page heading on the dashboard.
    const title = widget.querySelector(".widget-title")
    if (workspace) title?.removeAttribute("aria-level")
    else title?.setAttribute("aria-level", "2")
    widget.querySelector(".widget-pin")?.setAttribute("aria-pressed", String(Boolean(placement.pinned)))
    this.showNote(widget, placement.feedback_note)
  }

  // The short "Moved up" label on a widget whose place the visitor's own
  // feedback changed; the full sentence is its tooltip and accessible name.
  showNote(widget, note) {
    const badge = widget.querySelector(".widget-note")
    if (!badge) return
    badge.hidden = !note
    badge.textContent = note ? note.split(" because")[0].split(" to make")[0] : ""
    badge.title = note || ""
    badge.setAttribute("aria-label", note || "")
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
  rowsTemplate(count, headingRows) {
    const headings = new Set(headingRows)
    return Array.from({ length: count }, (_, i) => (headings.has(i + 1) ? "auto" : "var(--row-h)")).join(" ")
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

  // The widget library: parked widgets grouped by area (in the areas'
  // fixed order), each group with its count, in plan order within a group.
  renderDock(parked, widgets) {
    const { order = [], of = {} } = this.areasValue
    const groups = new Map(order.map((area) => [area, []]))
    parked.forEach((entry) => groups.get(of[entry.widget_id])?.push(entry))
    const sections = [...groups].filter(([, entries]) => entries.length > 0).map(([area, entries]) => {
      const section = document.createElement("section")
      section.className = "library-group"
      section.setAttribute("aria-label", `${area}, ${entries.length} ${entries.length === 1 ? "widget" : "widgets"}`)
      const title = document.createElement("p")
      title.className = "library-group-title"
      title.setAttribute("aria-hidden", "true")
      const count = document.createElement("span")
      count.className = "num"
      count.textContent = entries.length
      title.append(`${area} `, count)
      const list = document.createElement("ul")
      list.className = "library-items"
      list.append(...entries.map((entry) => this.buildChip(entry, widgets)))
      section.append(title, list)
      return section
    })
    this.dockListTarget.replaceChildren(...sections)
    this.dockCountTarget.textContent = parked.length
    this.libraryBadgeTarget.textContent = parked.length
    this.dockTarget.hidden = parked.length === 0
  }

  buildChip(entry, widgets) {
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
  }

  // "Your goal" with no goal on screen: this browser's recent goals, or a hint.
  renderRecent() {
    const recent = this.recentGoals().slice(0, 4)
    this.recentListTarget.replaceChildren(...recent.map((goal) => {
      const item = this.recentTemplateTarget.content.firstElementChild.cloneNode(true)
      const button = item.querySelector("button")
      button.dataset.morphGoalParam = goal
      button.querySelector(".side-text").textContent = goal
      button.title = goal
      return item
    }))
    this.recentListTarget.hidden = recent.length === 0
    this.recentHintTarget.hidden = recent.length > 0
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
    delete this.messageTarget.dataset.kind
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
    const recent = [goal, ...this.recentGoals().filter((other) => other !== goal)].slice(0, RECENT_LIMIT)
    try {
      window.localStorage.setItem(RECENT_KEY, JSON.stringify(recent))
    } catch (error) {
      // Private browsing: recent goals simply are not kept.
    }
    this.renderRecent()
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
      return new Promise((resolve) => {
        const timer = setTimeout(resolve, FRAME_TIMEOUT_MS)
        // A failed load shows the widget's error state; the morph does not wait for it.
        ;["turbo:frame-missing", "turbo:fetch-request-error"].forEach((type) => frame.addEventListener(type, resolve, { once: true }))
        frame.addEventListener("turbo:before-fetch-response", (event) => { if (!event.detail.fetchResponse.succeeded) resolve() }, { once: true })
        frame.addEventListener("turbo:frame-load", () => {
          frame.dataset.context = key
          this.figureLoaded(placement.widget_id)
          clearTimeout(timer)
          resolve()
        }, { once: true })
        frame.src = this.frameUrl(placement.widget_id)
      })
    })
    return Promise.all(loads)
  }

  // Where a widget's content is loaded from for the goal on screen.
  frameUrl(id) {
    const url = new URL(this.widgetUrlValue.replace("__ID__", id), window.location.origin)
    if (this.plan.intent) url.searchParams.set("intent", JSON.stringify(this.plan.intent))
    return url.pathname + url.search
  }

  // Fresh content arrived: the frame is ready, or has nothing to show.
  frameLoaded(event) {
    const frame = event.target.closest?.("turbo-frame.widget-body")
    if (frame) frame.dataset.state = frame.querySelector(".widget-state-empty") ? "empty" : "ready"
  }

  // A widget's reload failed (the server answered with an error, or could
  // not be reached): say so in the widget's own box and offer a retry.
  // While a reload is in flight the stylesheet shows the loading state.
  frameFailed(event) {
    const frame = event.target.closest?.("turbo-frame.widget-body")
    if (!frame) return
    event.preventDefault() // otherwise Turbo would leave the page for the error response
    frame.replaceChildren(this.errorTemplateTarget.content.cloneNode(true))
    frame.dataset.state = "error"
    frame.dataset.context = "" // not loaded for any goal: the next morph tries again
  }

  retryWidget(event) {
    const frame = event.target.closest("turbo-frame.widget-body")
    const id = frame.closest(".widget").dataset.widgetId
    frame.addEventListener("turbo:frame-load", () => {
      frame.dataset.context = this.plan.context_key || this.contextKeyValue
      this.figureLoaded(id)
    }, { once: true })
    frame.removeAttribute("src") // so that setting it again always fetches
    frame.src = this.frameUrl(id)
  }

  // ---- Small helpers -------------------------------------------------------------

  viewport() {
    const width = this.gridTarget.clientWidth
    if (width <= PHONE_MAX) return "phone"
    return width <= TABLET_MAX ? "tablet" : "desktop"
  }

  // The server reads this cookie to plan a reloaded goal for the right viewport.
  rememberViewport() {
    document.cookie = `morph_viewport=${this.viewport()}; path=/; max-age=31536000; samesite=lax`
  }

  taskType() {
    return this.plan.intent ? this.plan.intent.task_type : null
  }

  // Sends JSON to a write endpoint with the page's CSRF token. Returns
  // true on success; feedback failing must never break the page.
  async send(url, method, body = null, options = {}) {
    return (await this.sendJson(url, method, body, options)).ok
  }

  // The same, also returning any JSON the server answered with.
  async sendJson(url, method, body = null, { keepalive = false } = {}) {
    try {
      const response = await fetch(url, {
        method, keepalive,
        headers: {
          "Content-Type": "application/json", Accept: "application/json",
          "X-CSRF-Token": document.querySelector('meta[name="csrf-token"]')?.content || "",
        },
        body: body ? JSON.stringify(body) : null,
      })
      const json = response.headers.get("Content-Type")?.includes("json") && response.status !== 204
      return { ok: response.ok, data: json ? await response.json() : null }
    } catch (error) {
      return { ok: false, data: null }
    }
  }

  titleOf(id) {
    return this.widget(id)?.querySelector(".widget-title")?.textContent || id
  }

  announceText(text) {
    this.statusTarget.textContent = text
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

  // Step headings stop below the sticky top bar, so its height is
  // published as a CSS custom property.
  measureBars() {
    document.documentElement.style.setProperty("--bar-h", `${this.barTarget.offsetHeight}px`)
  }

  // Highlights the step whose heading was last scrolled past.
  markCurrentStep() {
    if (this.plan.flow === "stepped" || Date.now() < (this.ignoreScrollUntil || 0)) return
    const headings = [...this.gridTarget.querySelectorAll(".step-heading")]
    if (headings.length === 0) return
    const line = this.barTarget.getBoundingClientRect().bottom + 32
    const passed = headings.filter((heading) => heading.getBoundingClientRect().top <= line)
    this.setCurrentStep((passed.at(-1) || headings[0]).dataset.step)
  }

  setCurrentStep(key) {
    this.currentStep = key
    this.stepperTarget.querySelectorAll("button").forEach((button) => {
      if (button.dataset.step === key) button.setAttribute("aria-current", "step")
      else button.removeAttribute("aria-current")
    })
  }

  // ---- Staying clickable during a morph ---------------------------------------------
  //
  // While a view transition runs, the browser sends every pointer event to
  // the page root: nothing underneath can be clicked. So a click during a
  // morph is passed on by hand. The control under the pointer is found
  // from its box, the rest of the motion is skipped (the layout is already
  // final underneath), and the control is activated. The stagger therefore
  // never makes anyone wait.
  clickThrough(event) {
    if (!this.transition || event.target !== document.documentElement) return
    const control = this.controlAt(event.clientX, event.clientY)
    if (!control) return
    event.preventDefault()
    event.stopPropagation()
    this.transition.skipTransition()
    control.focus({ preventScroll: true })
    control.click()
  }

  // The control at a point on screen. Planes are searched front to back,
  // and within a plane the later element wins, as it would be on top.
  controlAt(x, y) {
    const planes = [this.inspectorTarget.open ? this.inspectorTarget : null, this.sidebarTarget,
                    this.barTarget, this.dockTarget, this.gridTarget].filter(Boolean)
    for (const plane of planes) {
      const hit = [...plane.querySelectorAll("a[href], button:not([disabled]), input, select, summary")].reverse().find((control) => {
        const box = control.getBoundingClientRect()
        return box.width > 0 && x >= box.left && x <= box.right && y >= box.top && y <= box.bottom
      })
      if (hit) return hit
      const box = plane.getBoundingClientRect()
      // A plane in front swallows a click on its own empty space.
      if (plane !== this.gridTarget && box.width > 0 && x >= box.left && x <= box.right && y >= box.top && y <= box.bottom) return null
    }
    return null
  }

  // ---- Choreography: how a morph moves ---------------------------------------------
  //
  // The browser's view transition gives every widget, dock chip and step
  // heading its own snapshot. This choreography animates those snapshots
  // with transform and opacity only:
  //
  //   travel  a thing that exists before and after flies from its old box
  //           to its new one (a parked widget and its dock chip share one
  //           name, so "into the dock" is a travel too)
  //   enter   a thing that is new fades up into place
  //   exit    a thing that is gone fades away
  //
  // Widgets leave in step order, a little apart, so the eye can follow.

  // Where every named thing is on screen right now, by its transition name.
  // scene: on a first visit, the plan about to be applied. A widget that is
  // not on screen then takes off from its miniature in the hero scene (the
  // first-visit hand-off).
  rects({ scene = null } = {}) {
    const found = new Map()
    const add = (name, element, kind) => {
      const box = element.getBoundingClientRect()
      const seen = box.bottom > 0 && box.top < window.innerHeight
      if (box.width > 0 && box.height > 0) found.set(name, { box, kind, seen, element, id: element.dataset.widgetId || element.dataset.step })
    }
    this.gridTarget.querySelectorAll(".widget:not([hidden]):not([data-off-step])").forEach((el) => add(`widget-${el.dataset.widgetId}`, el, "widget"))
    this.dockListTarget.querySelectorAll(".dock-chip").forEach((el) => add(`widget-${el.dataset.widgetId}`, el, "chip"))
    this.gridTarget.querySelectorAll(".step-heading:not([data-off-step])").forEach((el) => add(`step-${el.dataset.step}`, el, "heading"))
    if (scene) {
      // Only miniatures with somewhere on screen to go are photographed:
      // widgets the plan parks (they fly to the dock) and widgets it places
      // within the first screenful. The rest fade with the hero.
      const grid = getComputedStyle(this.gridTarget)
      const screenful = Math.max(1, Math.floor(window.innerHeight / (parseFloat(grid.gridAutoRows) + parseFloat(grid.rowGap))))
      const firstStep = scene.flow === "stepped" ? scene.steps[0]?.key : null
      const going = new Set([
        ...scene.parked.map((entry) => entry.widget_id),
        ...scene.placements.filter((placement) => placement.row <= screenful && (!firstStep || placement.step === firstStep)).map((placement) => placement.widget_id),
      ])
      const stage = this.sceneTarget.getBoundingClientRect()
      this.sceneTarget.querySelectorAll(".scene-cell").forEach((cell) => {
        const name = `widget-${cell.dataset.widgetId}`
        const real = found.get(name)
        const box = cell.getBoundingClientRect()
        if (!going.has(cell.dataset.widgetId) || real?.seen || box.top >= stage.bottom || box.bottom <= stage.top) return
        found.set(name, { box, kind: "cell", seen: true, element: cell, id: cell.dataset.widgetId, real: real?.element })
      })
    }
    // During the hand-off the command bar travels too, from the hero to the top bar.
    if (this.handoff) add("command", this.commandTarget, "command")
    return found
  }

  // The browser takes a picture of every element that has a transition
  // name, and that is the costly part of starting a morph. So only things
  // that are on screen before or after keep their name; a widget far below
  // the fold at both ends is left out and simply is where it is.
  nameSnapshots(before, after = null) {
    const now = after || before
    now.forEach((thing, name) => {
      const was = before.get(name)
      // A miniature lends its place only to something that ends up on screen.
      const wasSeen = was?.seen && (was.kind !== "cell" || !after || thing.seen)
      thing.element.style.viewTransitionName = wasSeen || (after ? thing.seen : false) ? name : "none"
      // One name, one element: the real widget gives its name up to its miniature.
      if (!after && thing.real) thing.real.style.viewTransitionName = "none"
    })
    if (after) before.forEach((thing) => { if (thing.kind === "cell") thing.element.style.viewTransitionName = "" })
  }

  // Works out each thing's move from where it was (before) to where it is
  // now (after). Returns a list of { name, kind, from, to, delay, duration }.
  choreograph(before, after, plan, fresh) {
    // When each widget leaves: by step, then by place within the step.
    const departure = new Map()
    plan.steps.forEach((step, stepIndex) => {
      departure.set(`step-${step.key}`, Math.min(MAX_STAGGER_MS, stepIndex * STEP_STAGGER_MS))
      step.widget_ids.forEach((id, index) => {
        // On the dashboard there are no steps: a quick ripple in reading order.
        const wait = plan.intent ? stepIndex * STEP_STAGGER_MS + index * WIDGET_STAGGER_MS : index * 9
        departure.set(`widget-${id}`, Math.min(MAX_STAGGER_MS, wait))
      })
    })
    plan.parked.forEach((entry, index) => departure.set(`widget-${entry.widget_id}`, Math.min(160, 40 + index * 8)))

    const moves = []
    new Set([...before.keys(), ...after.keys()]).forEach((name) => {
      const was = before.get(name)
      const is = after.get(name)
      // Something off screen at both ends has no picture and does not move.
      if (!was?.seen && !is?.seen) return
      const delay = departure.get(name) || 0
      // A miniature whose widget lands off screen simply fades with the hero.
      if (was?.kind === "cell" && !is?.seen) {
        moves.push({ name, kind: "exit", delay: 0, duration: 180 })
        return
      }
      if (was && is) {
        // It exists at both ends, so it flies the real path between its two
        // boxes, even when one of them is past the edge of the window: a
        // widget from below the fold flies up into view, and one that is
        // moving below the fold flies down out of it.
        const still = Math.abs(was.box.left - is.box.left) < 1 && Math.abs(was.box.top - is.box.top) < 1 &&
                      Math.abs(was.box.width - is.box.width) < 1 && Math.abs(was.box.height - is.box.height) < 1
        const docking = was.kind !== is.kind // widget to chip, or chip to widget
        moves.push({ name, kind: still ? "stay" : "travel", from: was.box, to: is.box, lifted: !docking && is.kind === "widget",
                     hadPicture: was.seen, hasPicture: is.seen, delay, duration: docking ? DOCK_MS : TRAVEL_MS,
                     id: is.id, lands: is.kind === "widget" && is.seen, isNew: !was.seen || docking })
      } else if (is) {
        // Headings arrive as their step's first widget is landing.
        const wait = is.kind === "heading" ? delay + TRAVEL_MS - ENTER_MS : delay
        moves.push({ name, kind: "enter", delay: Math.max(0, wait), duration: ENTER_MS, id: is.id, lands: is.kind === "widget", isNew: true })
      } else {
        moves.push({ name, kind: "exit", delay: 0, duration: 180 })
      }
    })
    return moves
  }

  // Animates the snapshots. Runs when the view transition is ready.
  fly(moves) {
    const root = document.documentElement
    const run = (part, name, keyframes, timing) => {
      try {
        // Kept, so they can be cancelled: an animation on a snapshot is
        // bound to the snapshot's NAME, and would otherwise carry on into
        // the next morph's snapshot of the same widget.
        this.flights.push(root.animate(keyframes, { pseudoElement: `::view-transition-${part}(${name})`, fill: "both", ...timing }))
      } catch (error) {
        // No snapshot by that name (it was off screen): nothing to animate.
      }
    }
    // Read every moving box's size first, then start the animations, so
    // reading and writing are never interleaved.
    const travelling = moves.filter((move) => move.kind === "travel")
    travelling.forEach((move) => {
      const style = getComputedStyle(root, `::view-transition-group(${move.name})`)
      move.box = { width: parseFloat(style.width), height: parseFloat(style.height) }
    })
    moves.forEach((move) => {
      const timing = { delay: move.delay, duration: move.duration, easing: TRAVEL_EASING }
      if (move.kind === "travel") {
        if (!move.box.width || !move.box.height) return // no picture was taken
        // One transform takes the box from where the widget was to where it
        // is now. The box's own size is whichever picture the browser took
        // (the new one if there is one), hence the scale at both ends.
        const at = (place) => `translate(${place.left}px, ${place.top}px) scale(${place.width / move.box.width}, ${place.height / move.box.height})`
        run("group", move.name, [{ transform: at(move.from) }, { transform: at(move.to) }], timing)
        // Lift off the grid and tilt a little at the top of the arc.
        if (move.lifted) run("image-pair", move.name, [{ transform: "none" }, { transform: "translateZ(70px) rotateX(2.5deg)", offset: 0.4 }, { transform: "none" }], timing)
        if (move.hadPicture && move.hasPicture) {
          run("old", move.name, [{ opacity: 1 }, { opacity: 0, offset: 0.55 }, { opacity: 0 }], timing)
          run("new", move.name, [{ opacity: 0 }, { opacity: 1, offset: 0.6 }, { opacity: 1 }], timing)
        } else {
          // Only one end was on screen: its picture makes the whole trip.
          run("old", move.name, [{ opacity: move.hadPicture ? 1 : 0 }, { opacity: move.hadPicture ? 1 : 0 }], timing)
          run("new", move.name, [{ opacity: move.hadPicture ? 0 : 1 }, { opacity: move.hadPicture ? 0 : 1 }], timing)
        }
      } else if (move.kind === "stay") {
        run("old", move.name, [{ opacity: 0 }, { opacity: 0 }], { duration: 1 })
      } else if (move.kind === "enter") {
        run("new", move.name, [{ opacity: 0 }, { opacity: 1 }], timing)
        run("image-pair", move.name, [{ transform: "translateY(10px)" }, { transform: "none" }], timing)
      } else {
        run("old", move.name, [{ opacity: 1 }, { opacity: 0 }], timing)
        run("image-pair", move.name, [{ transform: "none" }, { transform: "translateY(-6px)" }], timing)
      }
    })
  }

  // The draw-in: charts are uncovered and bars grow (in the stylesheet, at
  // --land ms). Only a widget that was not on screen before does this, and
  // only once it has landed: until that moment its charts are complete, so
  // nothing is ever seen travelling blank. A widget that was already on
  // screen keeps its charts and its figures exactly as they were.
  startLanding(moves) {
    const arriving = moves.filter((move) => move.lands && move.isNew)
    arriving.forEach((move) => {
      const widget = this.widget(move.id)
      if (!widget) return
      widget.style.setProperty("--land", move.delay + move.duration)
      widget.classList.add("is-landing")
    })
    const last = Math.max(0, ...arriving.map((move) => move.delay + move.duration))
    if (arriving.length) this.landingTimer = this.after(last + UNCOVER_MS + 60, () => this.endLanding())
  }

  // ---- Counting figures ----------------------------------------------------------
  //
  // A large KPI figure counts only when its value really changed: when a
  // widget's content has been reloaded for a goal's bank, merchant or time
  // range and the number is different. It counts from the old value.
  rememberFigures() {
    this.figures = new Map()
    this.gridTarget.querySelectorAll("article.widget").forEach((widget) => {
      const figure = this.figureIn(widget)
      if (figure) this.figures.set(widget.dataset.widgetId, figure.textContent.trim())
    })
  }

  // A card's big figure: just the number, not its currency or unit.
  figureIn(widget) {
    return widget?.querySelector(".metric .metric-num") || widget?.querySelector(".metric")
  }

  figureLoaded(id) {
    const figure = this.figureIn(this.widget(id))
    if (!figure) return
    const now = figure.textContent.trim()
    const was = this.figures.get(id)
    this.figures.set(id, now)
    if (was === undefined || was === now || !this.motionWanted()) return
    const from = was.match(/\d[\d,]*(\.\d+)?/)
    this.countUp(figure, from ? parseFloat(from[0].replace(/,/g, "")) : 0)
  }

  // No travel, counting or draw-in in the reduced-motion and simplified
  // profiles, when the system asks for reduced motion, or while typing.
  motionWanted() {
    const field = document.activeElement
    const typing = ["INPUT", "TEXTAREA"].includes(field?.tagName) && field.value !== ""
    return document.documentElement.dataset.motion !== "none" && !typing &&
           !window.matchMedia("(prefers-reduced-motion: reduce)").matches
  }

  // Runs something after a delay, measured on the animation clock so it
  // keeps time with the choreography. Returns a handle with cancel().
  after(ms, action) {
    const timer = this.element.animate([{ opacity: 1 }, { opacity: 1 }], { duration: ms })
    timer.finished.then(action).catch(() => {}) // cancelled: do nothing
    return timer
  }

  // Counts a big figure from its old value to its new one. Only the display
  // counts: screen readers get the final value throughout, because the
  // changing text is aria-hidden and the real value sits beside it,
  // visually hidden.
  countUp(figure, from) {
    const final = figure.textContent.trim()
    const match = final.match(/\d[\d,]*(\.\d+)?/)
    if (!match) return
    const target = parseFloat(match[0].replace(/,/g, ""))
    const decimals = (match[1] || ".").length - 1
    const grouped = match[0].includes(",")
    const format = (value) => (grouped
      ? value.toLocaleString("en-IN", { minimumFractionDigits: decimals, maximumFractionDigits: decimals })
      : value.toFixed(decimals))
    const [prefix, suffix] = [final.slice(0, match.index), final.slice(match.index + match[0].length)]

    const spoken = document.createElement("span")
    spoken.className = "sr-only"
    spoken.textContent = final
    const shown = document.createElement("span")
    shown.setAttribute("aria-hidden", "true")
    shown.textContent = `${prefix}${format(from)}${suffix}`
    figure.replaceChildren(spoken, shown)
    figure.closest(".widget")?.classList.add("is-counting")

    // An animation that changes nothing, used as the clock, so the count
    // keeps time with the rest of the choreography and can be cancelled.
    const clock = figure.animate([{ opacity: 1 }, { opacity: 1 }], { duration: COUNT_MS, fill: "both" })
    const count = { figure, final, clock }
    this.counts = [...(this.counts || []), count]
    const tick = () => {
      if (!this.counts.includes(count)) return
      const progress = clock.effect.getComputedTiming().progress ?? 0
      // Touch the page only when the digits change.
      const text = `${prefix}${format(from + (target - from) * (1 - (1 - progress) ** 3))}${suffix}`
      if (text !== shown.textContent) shown.textContent = text
      if (clock.playState === "finished" || !figure.isConnected) this.finishCount(count)
      else requestAnimationFrame(tick)
    }
    requestAnimationFrame(tick)
  }

  finishCount(count) {
    this.counts = this.counts.filter((other) => other !== count)
    count.clock.cancel()
    if (count.figure.isConnected) count.figure.textContent = count.final
    count.figure.closest(".widget")?.classList.remove("is-counting")
  }

  // Ends every landing effect at once: figures show their final values,
  // covers and markers are gone. Called when the effects have run their
  // course, and before any new morph, so nothing is ever left half-done.
  settle() {
    this.land()
    this.endLanding()
    this.understoodTimer?.cancel()
    this.element.classList.remove("is-understood")
  }

  // Cancels every snapshot animation of the morph that is ending.
  land() {
    this.flights.forEach((animation) => animation.cancel())
    this.flights = []
  }

  endLanding() {
    this.landingTimer?.cancel()
    ;(this.counts || []).forEach((count) => this.finishCount(count))
    this.gridTarget.querySelectorAll(".is-landing").forEach((widget) => widget.classList.remove("is-landing"))
  }

  // The goal was understood: the command bar's edge sweeps across and the
  // tokens and steps arrive one after another (the stylesheet does both).
  markUnderstood() {
    ;[this.understandingTarget, this.stepperTarget].forEach((list) => {
      [...list.children].forEach((child, index) => child.style.setProperty("--i", index))
    })
    this.element.classList.add("is-understood")
    this.understoodTimer = this.after(1000, () => this.element.classList.remove("is-understood"))
  }

  // ---- Dwell time -------------------------------------------------------------------

  // Counts, second by second, how long each placed widget is really looked
  // at during one run of a goal, and reports it to the server.
  startDwellTracking() {
    this.dwellSeconds = {}   // widget id -> seconds counted this run
    this.dwellRun = this.newRunId()
    this.onScreen = new Set()
    this.lastActivity = Date.now()
    this.dwellObserver = new IntersectionObserver((entries) => {
      entries.forEach((entry) => {
        const id = entry.target.dataset.widgetId
        if (entry.intersectionRatio >= DWELL_VISIBLE_SHARE) this.onScreen.add(id)
        else this.onScreen.delete(id)
      })
    }, { threshold: [0, DWELL_VISIBLE_SHARE, 1] })
    this.gridTarget.querySelectorAll(".widget").forEach((widget) => this.dwellObserver.observe(widget))
    this.dwellTimer = setInterval(() => this.countDwell(), 1000)
  }

  noteActivity() {
    this.lastActivity = Date.now()
  }

  // One tick. Nothing is counted on the dashboard, in a hidden tab, or
  // after 30 seconds without any sign of the user.
  countDwell() {
    if (!this.plan.intent || document.visibilityState !== "visible") return
    if (Date.now() - this.lastActivity > DWELL_IDLE_AFTER_MS) return
    this.onScreen.forEach((id) => {
      const widget = this.widget(id)
      if (!widget || widget.hidden) return
      this.dwellSeconds[id] = Math.min(DWELL_MAX_SECONDS, (this.dwellSeconds[id] || 0) + 1)
    })
  }

  // Reports the seconds counted so far for this run. With newRun the
  // counters start again under a new run id.
  flushDwell({ newRun = false } = {}) {
    const task = this.taskType()
    const widgets = Object.fromEntries(Object.entries(this.dwellSeconds || {}).filter(([, seconds]) => seconds > 0))
    if (task && Object.keys(widgets).length > 0) {
      this.send(this.dwellUrlValue, "POST", { task_type: task, run: this.dwellRun, goal: this.goal, widgets }, { keepalive: true })
    }
    if (newRun) {
      this.dwellSeconds = {}
      this.dwellRun = this.newRunId()
    }
  }

  newRunId() {
    return window.crypto?.randomUUID ? window.crypto.randomUUID() : `run-${Date.now()}-${Math.random().toString(16).slice(2)}`
  }

  // ---- Inspector content ----------------------------------------------------------

  // Builds the drawer from the plan on screen. Every number shown is the
  // planner's own, taken from the plan as the server sent it.
  renderInspector() {
    const plan = this.plan
    const body = this.inspectorBodyTarget
    if (!plan.intent) {
      body.replaceChildren(
        this.section("Goal", [this.line(`No goal: this is the overview, the ${plan.placements.length} widgets most useful for keeping watch. The other ${plan.parked.length} are in the widget library.`)]),
        this.section("How a layout is decided", [this.line("Type a goal in the command bar. Each widget is then scored for that goal, and this panel shows the score, the step and the reason for every one.")]),
        // Nothing is scored without a goal, so these rows carry reasons only.
        this.section(`On the dashboard (${plan.placements.length})`, [this.list(plan.placements.map((entry) => this.reasonRow(entry)), "inspector-widgets")]),
        this.section(`In the widget library (${plan.parked.length})`, [this.list(plan.parked.map((entry) => this.reasonRow(entry)), "inspector-widgets")])
      )
      return
    }

    const intent = plan.intent
    const understood = [
      this.fact("Task", TASK_LABELS[intent.task_type]),
      this.fact("Time", TIME_LABELS[intent.time_range.preset]),
      this.fact("Urgency", URGENCY_LABELS[intent.urgency]),
    ]
    ENTITY_TOKENS.forEach(({ kind, label }) => {
      const names = (intent.entities[kind] || []).map((code) => this.optionLabel(kind, code))
      if (names.length > 0) understood.push(this.fact(label, names.join(", ")))
    })
    const sure = typeof this.engine.confidence === "number" ? `${Math.round(this.engine.confidence * 100)}% sure` : "confidence not given"
    understood.push(this.fact("Understood by", `${this.engine.label || "the server"}${this.engine.cached ? ", remembered answer" : ""} · ${sure}`))

    const sections = [
      this.section("Goal", [this.line(this.goal || "")]),
      this.section("What was understood", [this.list(understood, "inspector-facts")]),
      this.section("What changed from the previous layout", this.changes()),
      this.section("How each score is worked out", [this.line("score = (task fit + 0.3 × entity match + urgency boost) × learned weight")]),
    ]
    plan.steps.forEach((step, index) => {
      const rows = plan.placements.filter((placement) => placement.step === step.key).map((placement) => this.widgetRow(placement, placement.size))
      sections.push(this.section(`Step ${index + 1}: ${step.title}`, [this.list(rows, "inspector-widgets")]))
    })
    sections.push(this.section(`In the widget library (${plan.parked.length})`, [this.list(plan.parked.map((entry) => this.widgetRow(entry, null)), "inspector-widgets")]))
    body.replaceChildren(...sections)
  }

  // One widget: its title, score, the score's parts and its reason.
  widgetRow(entry, size) {
    const item = document.createElement("li")
    item.className = "inspector-widget"
    item.dataset.widgetId = entry.widget_id
    const head = document.createElement("p")
    head.className = "inspector-widget-head"
    const name = document.createElement("strong")
    name.textContent = this.titleOf(entry.widget_id)
    const score = document.createElement("span")
    score.className = "inspector-score num"
    score.dataset.part = "score"
    score.textContent = entry.score.toFixed(2)
    head.append(name, size ? ` · ${size}` : "", score)
    item.append(head)
    // A bar for the score, which glides when feedback changes it. It
    // starts at the length it last had, then moves to the new one.
    const bar = document.createElement("span")
    bar.className = "score-bar"
    bar.setAttribute("aria-hidden", "true")
    const fill = document.createElement("i")
    const length = Math.min(1, entry.score / 2).toFixed(3)
    fill.style.setProperty("--v", this.barLengths?.[entry.widget_id] ?? length)
    requestAnimationFrame(() => fill.style.setProperty("--v", length))
    this.barLengths = { ...this.barLengths, [entry.widget_id]: length }
    bar.append(fill)
    item.append(bar)

    if (entry.parts) {
      const parts = document.createElement("p")
      parts.className = "inspector-parts num"
      const part = (name, value, digits) => {
        const span = document.createElement("span")
        span.dataset.part = name
        span.textContent = Number(value).toFixed(digits)
        return span
      }
      parts.append("(", part("fit", entry.parts.fit, 2), " task fit + 0.3 × ", part("entity_match", entry.parts.entity_match, 2),
                   " entity match + ", part("urgency_boost", entry.parts.urgency_boost, 2), " urgency) × ",
                   part("weight", entry.parts.weight, 2), " learned weight")
      item.append(parts)
    }
    const reason = document.createElement("p")
    reason.className = "inspector-reason"
    reason.textContent = entry.reason
    item.append(reason)
    return item
  }

  // One widget on the dashboard with no goal: its title and why it is there.
  reasonRow(entry) {
    const item = document.createElement("li")
    item.className = "inspector-widget"
    item.dataset.widgetId = entry.widget_id
    const head = document.createElement("p")
    head.className = "inspector-widget-head"
    const name = document.createElement("strong")
    name.textContent = this.titleOf(entry.widget_id)
    head.append(name)
    const reason = document.createElement("p")
    reason.className = "inspector-reason"
    reason.textContent = entry.reason
    item.append(head, reason)
    return item
  }

  // What is different from the plan that was on screen before this one.
  changes() {
    const before = this.previousPlan
    if (!before) return [this.line("This is the first layout since the page loaded.")]
    const was = new Map(before.placements.map((placement) => [placement.widget_id, placement]))
    const now = new Map(this.plan.placements.map((placement) => [placement.widget_id, placement]))
    const names = (ids) => ids.map((id) => this.titleOf(id)).join(", ")
    const shown = [...now.keys()].filter((id) => !was.has(id))
    const parked = [...was.keys()].filter((id) => !now.has(id))
    const common = [...now.keys()].filter((id) => was.has(id))
    const orderBefore = [...was.keys()].filter((id) => now.has(id))
    const moved = common.filter((id, index) => orderBefore[index] !== id)
    const resized = common.filter((id) => was.get(id).size !== now.get(id).size)

    const lines = []
    if (shown.length > 0) lines.push(this.fact("Now shown", names(shown)))
    if (parked.length > 0) lines.push(this.fact("Now in the widget library", names(parked)))
    if (moved.length > 0) lines.push(this.fact("Changed order", names(moved)))
    if (resized.length > 0) lines.push(this.fact("Changed size", resized.map((id) => `${this.titleOf(id)} (${was.get(id).size} → ${now.get(id).size})`).join(", ")))
    return lines.length > 0 ? [this.list(lines, "inspector-facts inspector-changes")] : [this.line("Nothing changed: the same widgets in the same places.")]
  }

  optionLabel(kind, code) {
    return (this.optionsValue[kind] || []).find((option) => option.code === code)?.label || code
  }

  section(title, children) {
    const section = document.createElement("section")
    section.className = "inspector-section"
    const heading = document.createElement("h3")
    heading.textContent = title
    section.append(heading, ...children)
    return section
  }

  line(text) {
    const paragraph = document.createElement("p")
    paragraph.textContent = text
    return paragraph
  }

  fact(label, value) {
    const item = document.createElement("li")
    const name = document.createElement("span")
    name.className = "inspector-fact-label"
    name.textContent = `${label}:`
    item.append(name, ` ${value}`)
    return item
  }

  list(items, className) {
    const list = document.createElement("ul")
    list.className = className
    list.append(...items)
    return list
  }

  // Tells screen-reader users what just changed.
  announce(plan, goal) {
    if (!plan.intent) {
      this.statusTarget.textContent = `Layout changed. The dashboard: ${plan.placements.length} widgets, ${plan.parked.length} in the widget library.`
      return
    }
    const steps = `${plan.steps.length} ${plan.steps.length === 1 ? "step" : "steps"}`
    const shown = plan.flow === "stepped" ? ", one step at a time" : ""
    const current = plan.steps.find((step) => step.key === this.currentStep) || plan.steps[0]
    this.statusTarget.textContent =
      `Layout changed. ${steps}, ${plan.placements.length} widgets${shown}. Step ${plan.steps.indexOf(current) + 1}: ${current.title}.`
  }
}
