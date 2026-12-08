import { Controller } from "@hotwired/stimulus"

// The command bar's suggestion list: an ARIA combobox with a listbox popup.
// Focus stays in the text field; the arrow keys move an "active" option that
// screen readers announce.
//
// What it offers as the user types:
//   1. "Run as typed", with what the rules tier understands right now shown
//      as tokens (from GET /understand: rules and catalogue only, never the
//      language model).
//   2. Goals that match: recent goals and the suggested goals, with the
//      matching part marked.
//   3. Completions for the word being typed: banks, merchants, payment
//      methods and failure reasons from the catalogue already in the page
//      (one wrong letter is forgiven), and payment references.
//   4. If nothing matches: says so and offers the suggested goals.
//
// Matching goals and entities happens here, in the browser, on every
// keystroke, so the list never waits for the network. Only the
// "understood" tokens and payment references come from the server, a
// moment later; the row they fill is already there, so nothing shifts.
//
// The list opens and closes without animation: it is driven from the
// keyboard, many times a day.
const RECENT_KEY = "morph.recentGoals"
const UNDERSTAND_AFTER_MS = 30
const KIND_LABELS = { banks: "Bank", merchants: "Merchant", payment_methods: "Method", failure_reasons: "Reason", transaction_refs: "Payment" }
const TASKS = { investigate: "Investigate", report: "Report", resolve: "Resolve", compare: "Compare", monitor: "Monitor" }
const TIMES = { today: "Today", last_hour: "Last hour", yesterday: "Yesterday", last_7d: "Last 7 days", custom: "Custom range" }
const SHOWN = { goals: 5, entities: 6 }

export default class extends Controller {
  static targets = ["input", "popup", "list", "none"]
  static values = { url: String, options: Object, goals: Array }

  connect() {
    this.options = []       // what is in the list now: { id, kind, value, run }
    this.active = -1        // index of the active option, or -1 for the text field
    this.understood = null  // the server's answer for this.understoodFor
    this.references = []
    this.close = this.close.bind(this)
  }

  disconnect() {
    clearTimeout(this.timer)
    this.request?.abort()
  }

  // ---- Events --------------------------------------------------------------------

  typed() {
    this.render()
    this.askServer()
  }

  keydown(event) {
    // While an input method is composing (Japanese, Chinese, Korean), Enter
    // and the arrows belong to it: they confirm or pick text, not a goal.
    if (event.isComposing || event.keyCode === 229) {
      if (event.key === "Enter") event.preventDefault() // nor does it submit the form
      return
    }
    const open = !this.popupTarget.hidden
    if (event.key === "ArrowDown" || event.key === "ArrowUp") {
      event.preventDefault()
      if (!open) {
        this.typed()
        return
      }
      const step = event.key === "ArrowDown" ? 1 : -1
      // Past either end the "active option" is the text field again.
      const next = this.active + step
      this.activate(next >= this.options.length ? -1 : next < -1 ? this.options.length - 1 : next)
    } else if (event.key === "Escape" && open) {
      event.preventDefault() // only the list closes; the goal on screen stays
      this.close()
    } else if (event.key === "Enter" && open && this.active >= 0) {
      event.preventDefault()
      this.choose(this.options[this.active])
    } else if (event.key === "Tab" && open) {
      // Tab completes a name: the active completion, or else the first one.
      const completion = this.options[this.active]?.complete ? this.options[this.active] : this.options.find((option) => option.complete)
      if (!completion) return
      event.preventDefault()
      this.choose(completion)
    }
  }

  // A click on an option. (mousedown is cancelled so the field keeps focus.)
  keepFocus(event) {
    event.preventDefault()
  }

  pick(event) {
    const option = this.options.find((candidate) => candidate.id === event.currentTarget.id)
    if (option) this.choose(option)
  }

  // Leaving the field closes the list.
  blurred() {
    this.close()
  }

  close() {
    clearTimeout(this.timer)
    this.popupTarget.hidden = true
    this.inputTarget.setAttribute("aria-expanded", "false")
    this.inputTarget.removeAttribute("aria-activedescendant")
    this.active = -1
  }

  // ---- Choosing ------------------------------------------------------------------

  choose(option) {
    if (option.complete) {
      // Replace the word being typed with the full name, ready for the next word.
      const text = this.inputTarget.value
      this.inputTarget.value = `${text.slice(0, text.length - this.lastWord(text).length)}${option.value} `
      this.typed()
    } else {
      if (option.value !== null) this.inputTarget.value = option.value
      this.close()
      this.inputTarget.form.requestSubmit()
    }
  }

  activate(index) {
    this.active = index
    this.listTarget.querySelectorAll("[role=option]").forEach((element, position) => {
      element.setAttribute("aria-selected", String(position === index))
    })
    const option = this.options[index]
    if (option) {
      this.inputTarget.setAttribute("aria-activedescendant", option.id)
      document.getElementById(option.id).scrollIntoView({ block: "nearest" })
    } else {
      this.inputTarget.removeAttribute("aria-activedescendant")
    }
  }

  // ---- The server's part: rules only -----------------------------------------------

  askServer() {
    clearTimeout(this.timer)
    const text = this.inputTarget.value.trim()
    if (!text) return
    this.timer = setTimeout(async () => {
      this.request?.abort()
      this.request = new AbortController()
      try {
        const response = await fetch(`${this.urlValue}?q=${encodeURIComponent(text)}`, { headers: { Accept: "application/json" }, signal: this.request.signal })
        if (!response.ok) return
        const answer = await response.json()
        if (answer.query !== this.inputTarget.value.trim()) return // the text has moved on
        this.understood = answer.understood
        this.understoodFor = answer.query
        this.references = answer.references
        if (!this.popupTarget.hidden) this.render({ keepActive: true })
      } catch (error) {
        // Aborted by a newer keystroke, or offline: the local suggestions stand.
      }
    }, UNDERSTAND_AFTER_MS)
  }

  // ---- Building the list ---------------------------------------------------------

  render({ keepActive = false } = {}) {
    const text = this.inputTarget.value
    const query = text.trim()
    const activeId = keepActive ? this.options[this.active]?.id : null
    const groups = []
    this.options = []

    if (query) {
      const fresh = this.understoodFor === query ? this.understood : undefined
      groups.push(this.group("Run", [this.runOption(query, fresh)]))
    }
    // Built in the order they are shown, so the arrow keys follow the list.
    const names = query ? this.completions(this.lastWord(text)) : []
    const goals = this.matchingGoals(query)
    if (names.length) groups.push(this.group("Complete the name (Tab)", names))
    if (goals.length) groups.push(this.group(query ? "Matching goals" : "Recent and suggested goals", goals))

    // Nothing matched and nothing understood: say so, and offer the suggested goals.
    const nothing = Boolean(query) && !goals.length && !names.length && this.understoodFor === query && !this.understood
    this.noneTarget.hidden = !nothing
    if (nothing) groups.push(this.group("Suggested goals", this.goalsValue.map((goal) => this.goalOption(goal, "", "Suggested"))))

    this.listTarget.replaceChildren(...groups)
    this.popupTarget.hidden = false
    // As tall as the room between the field and the bottom of the window
    // (it scrolls inside itself beyond that), so it is never cut off.
    const room = window.innerHeight - this.inputTarget.getBoundingClientRect().bottom - 18
    this.popupTarget.style.maxHeight = `${Math.max(160, Math.min(416, room))}px`
    this.inputTarget.setAttribute("aria-expanded", "true")
    this.activate(activeId ? this.options.findIndex((option) => option.id === activeId) : -1)
  }

  group(title, options) {
    const group = document.createElement("div")
    group.setAttribute("role", "group")
    group.setAttribute("aria-label", title)
    const heading = document.createElement("p")
    heading.className = "suggest-heading"
    heading.setAttribute("aria-hidden", "true")
    heading.textContent = title
    group.append(heading, ...options)
    return group
  }

  // One option: registers it and returns its element.
  option({ kind, value, complete = false, children }) {
    const element = document.createElement("div")
    element.id = `suggestion-${this.options.length}`
    element.className = "suggest-option"
    element.setAttribute("role", "option")
    element.setAttribute("aria-selected", "false")
    element.dataset.kind = kind
    element.dataset.action = "mousedown->suggest#keepFocus click->suggest#pick"
    element.append(...children)
    this.options.push({ id: element.id, kind, value, complete })
    return element
  }

  // "Run as typed", with the rules tier's reading. `understood` is
  // undefined while the answer for this text has not arrived yet.
  runOption(query, understood) {
    const tokens = document.createElement("span")
    tokens.className = "suggest-tokens"
    if (understood === undefined) {
      tokens.append(this.note("Reading…"))
    } else if (understood === null) {
      tokens.append(this.note("Nothing recognised yet"))
    } else {
      const parts = [["Task", TASKS[understood.task_type]], ["Time", TIMES[understood.time_range]],
                     ...(understood.urgency === "high" ? [["Urgency", "High"]] : []),
                     ...understood.entities.map((entity) => [KIND_LABELS[entity.kind], entity.label])]
      parts.forEach(([label, value]) => {
        const token = document.createElement("span")
        token.className = "suggest-token"
        const name = document.createElement("span")
        name.className = "suggest-token-label"
        name.textContent = label
        token.append(name, ` ${value}`)
        tokens.append(token)
      })
      if (!understood.confident) tokens.append(this.note("a best guess"))
    }
    const label = document.createElement("span")
    label.className = "suggest-text"
    label.textContent = `Run “${query}”`
    return this.option({ kind: "run", value: null, children: [label, tokens] })
  }

  note(text) {
    const note = document.createElement("span")
    note.className = "suggest-note"
    note.textContent = text
    return note
  }

  goalOption(goal, query, source) {
    return this.option({ kind: "goal", value: goal, children: [this.marked(goal, query), this.note(source)] })
  }

  // Recent goals first, then the suggested ones; with text, only those that
  // contain every word typed.
  matchingGoals(query) {
    const recent = this.recentGoals()
    const words = query.toLowerCase().split(/\s+/).filter(Boolean)
    const all = [...recent.map((goal) => [goal, "Recent"]), ...this.goalsValue.filter((goal) => !recent.includes(goal)).map((goal) => [goal, "Suggested"])]
    return all
      .filter(([goal]) => goal.toLowerCase() !== query.toLowerCase() && words.every((word) => goal.toLowerCase().includes(word)))
      .slice(0, SHOWN.goals)
      .map(([goal, source]) => this.goalOption(goal, words.at(-1) || "", source))
  }

  // Names from the catalogue that the word could be the start of.
  completions(word) {
    const typed = word.toLowerCase()
    if (typed.length < 2) return this.referenceOptions()
    const found = []
    Object.entries(this.optionsValue).forEach(([kind, entries]) => {
      entries.forEach((entry) => {
        const match = [...entry.label.toLowerCase().split(/[^a-z0-9]+/), entry.code.toLowerCase()].find((part) => this.startsLike(part, typed))
        if (!match || this.inputTarget.value.toLowerCase().includes(entry.label.toLowerCase())) return
        found.push({ kind, entry, exact: match.startsWith(typed) })
      })
    })
    found.sort((a, b) => Number(b.exact) - Number(a.exact))
    const names = found.slice(0, SHOWN.entities).map(({ kind, entry, exact }) => this.option({
      kind: "name", value: entry.label, complete: true,
      children: [this.marked(entry.label, exact ? typed : ""), this.note(KIND_LABELS[kind])],
    }))
    return [...names, ...this.referenceOptions()]
  }

  referenceOptions() {
    if (this.understoodFor !== this.inputTarget.value.trim()) return []
    return this.references.map((reference) => this.option({
      kind: "name", value: reference, complete: true,
      children: [this.marked(reference, this.lastWord(this.inputTarget.value)), this.note("Payment")],
    }))
  }

  // True when `part` starts with what was typed, forgiving one wrong,
  // missing or extra letter once three letters have been typed.
  startsLike(part, typed) {
    if (part.startsWith(typed)) return true
    if (typed.length < 3) return false
    return [typed.length - 1, typed.length, typed.length + 1].some((length) => length <= part.length && this.oneEdit(part.slice(0, length), typed))
  }

  // Edit distance of exactly one: a substitution, an insertion or a deletion.
  oneEdit(a, b) {
    if (Math.abs(a.length - b.length) > 1 || a === b) return false
    let i = 0
    while (i < a.length && i < b.length && a[i] === b[i]) i += 1
    if (a.length === b.length) return a.slice(i + 1) === b.slice(i + 1)
    return a.length > b.length ? a.slice(i + 1) === b.slice(i) : a.slice(i) === b.slice(i + 1)
  }

  // The text with the first match of `query` wrapped in <mark>.
  marked(text, query) {
    const span = document.createElement("span")
    span.className = "suggest-text"
    const at = query ? text.toLowerCase().indexOf(query.toLowerCase()) : -1
    if (at < 0) {
      span.textContent = text
    } else {
      const mark = document.createElement("mark")
      mark.textContent = text.slice(at, at + query.length)
      span.append(text.slice(0, at), mark, text.slice(at + query.length))
    }
    return span
  }

  lastWord(text) {
    return text.match(/\S*$/)[0]
  }

  recentGoals() {
    try {
      return JSON.parse(window.localStorage.getItem(RECENT_KEY)) || []
    } catch (error) {
      return []
    }
  }
}
