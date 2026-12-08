# Brief coverage

What the SNH'26 brief (SNH-WD-02, "WebMorph") and this project's spec
(`SPEC.md`) ask for, and where each one is, with the check that shows it.
Re-checked on 8 December 2026 on the `homepage` branch, live in Chrome 157
against the running app (at 1440 by 900, and at 390 by 844 both as a
desktop window and as a touch phone), not from earlier ratings.

- **Strong**: a judge sees it within seconds of using the app, without
  reading any docs, and a spec checks it.
- **Partial**: built and checked, with a limit stated here.
- **Missing**: not built.

## One click shows the brief being met

"Why this layout" (the **?** button in the header, or Ctrl I) opens on
**What shaped this layout**: one line naming the factors in play, then what
each one changed in the plan on screen. For the flagship goal on a desktop:

> Task: Investigate · Urgency: High · Screen: Wide · Device: Mouse ·
> History: None yet · Profile: Default · Density: Compact

The words come from the planner itself (`app/planner/plan_factors.rb`), so
they cannot drift from what is on screen. Checked by
`spec/planner/plan_factors_spec.rb` and `spec/system/brief_factors_spec.rb`.

## What the interface adapts to

| Factor | Rating | What a judge sees | Checked by |
|---|---|---|---|
| Task | Strong | Typing or choosing a goal turns the overview into that task's steps; "Task" in the inspector names the step order | `plan_factors_spec.rb`, `layout_planner_spec.rb` "other goals" |
| Device | Strong | A phone (touch) gets one step at a time, with Next and Previous and finger-sized targets. A desktop window of the same 390 px gets one column with every step in one scroll. "Device" says which, and why | `brief_factors_spec.rb` (both, live), `plan_factors_spec.rb`, `phone_and_profiles_spec.rb` |
| Available screen space | Strong | 12, 6 or 1 columns and room for 10, 8 or 6 widgets, by the width the layout really has: it re-plans when the window crosses a breakpoint or the inspector docks beside it. "Screen" names the width (Wide, Medium, Narrow) | `morph_spec.rb` "re-plans for the new viewport" |
| Interaction history | Strong | Pin a widget and it moves at once, its card saying "Moved up" (in full: "Moved up because you pinned it for investigations"); "History: 1 pin" in the inspector names what moved. Bring back three widgets that serve one task from the widget library and a notice offers that task's layout. The inspector says how to do both | `brief_factors_spec.rb`, `feedback_spec.rb`, `inferred_spec.rb` |
| Urgency | Strong | "Urgent: why are Kaveri Bank UPI payments failing?" raises nine widgets, and "Urgency: High" names them. "Simulate alert" morphs toward an investigation without typing, labelled as a simulation | `plan_factors_spec.rb`, `inferred_spec.rb` |
| User workflow | Strong | The steps follow the task's own order (Failed transactions → Root cause → Related events → Resolution for an investigation), shown as step headings and in the sidebar | `layout_planner_spec.rb` "orders the steps", `plan_factors_spec.rb` |
| Accessibility requirements | Strong | Five profiles in the sidebar re-plan the layout, not just the font: low vision and simplified get fewer, larger widgets, more space and one step at a time; simplified puts the cause first. "Profile" says what changed | `phone_and_profiles_spec.rb`, `brief_factors_spec.rb`; see the limit on assistive technology below |

## What changes with intent, not just width

| Change | Rating | What a judge sees | Checked by |
|---|---|---|---|
| Information hierarchy | Strong | Each step's best-scoring widget leads it at its largest size; the inspector lists every score | `layout_planner_spec.rb` "puts each step's lead widget first" |
| Component arrangement | Strong | One grid, packed per plan; parked widgets go to the widget library | `layout_planner_spec.rb` "grid invariants", "row fill" |
| Navigation | Strong | Each goal gets its own steps in the sidebar and step headings; on a phone, Next and Previous | `layout_planner_spec.rb` "other goals", `phone_and_profiles_spec.rb` |
| Interaction sequence | Strong | The step order per task; on a phone one step at a time; in the simplified profile the answer first (Root cause → Failed transactions → Resolution). "Task" and "Device" in the inspector state each | `brief_factors_spec.rb`, `plan_factors_spec.rb`, `phone_and_profiles_spec.rb` |
| Density | Strong, with a limit | Comfortable on the overview, compact in a goal's workspace, spacious for low vision and simplified; "Density" states it and what it was on the overview. The default change (overview to workspace) is tighter gaps and card padding with more, smaller widgets, not a different type size, so it is plainer in the inspector than on screen. The profiles' spacious change is obvious | `plan_factors_spec.rb`, `brief_factors_spec.rb` |
| Controls | Strong | Each goal is offered its own simulated controls, chosen by task, entities and urgency; control size follows the profile and the device | `control_planner_spec.rb`, `controls_spec.rb`, `phone_and_profiles_spec.rb` |

## The brief's example

| Item | Rating | What a judge sees | Checked by |
|---|---|---|---|
| A dashboard of widgets; "Investigate today's failed transactions" restructures it into Failed Transactions → Root Cause → Related Events → Resolution | Strong | It is the first suggested goal on the dashboard and the home page, and its four step headings are exactly these | `spec/requests/morph_spec.rb`, `layout_planner_spec.rb`, `plan_factors_spec.rb` |

## The six expected outputs

| Output | Rating | Where | Checked by |
|---|---|---|---|
| Intent detection | Strong for the suggested goals; Partial for free-form phrasing without a language-model key | `app/intent/` (rules tier, optional Groq tier, alert intent), `app/feedback/suggestion_detector.rb` (inferred from activity). The bar says which tier answered and how sure it is | `spec/intent/*`, `spec/system/inferred_spec.rb`, `spec/fixtures/goal_phrasings.yml` (47 phrasings; 6 not fully right by rules alone) |
| Dynamic UI generation | Strong | `app/planner/layout_planner.rb`, `app/planner/control_planner.rb` | `layout_planner_spec.rb` (no widget id in the source, no templates), `control_planner_spec.rb` |
| Component prioritization | Strong | scoring, budget, sizes and parking in `LayoutPlanner`; the inspector shows each score and its parts | `layout_planner_spec.rb` "scoring", "feedback inputs" |
| Task-specific navigation | Strong | steps from widget stages, the step navigation, step headings, one step at a time on phones | `layout_planner_spec.rb` "the stepped flow", `phone_and_profiles_spec.rb` |
| Real-time interface transformation | Strong | the morph, return, goal-to-goal and alert morphs (`morph_controller.js`); the hand-off from the home page | `morph_spec.rb`, `choreography_spec.rb`, `home_spec.rb`; frame rates in `docs/motion.md` (headless, see limits) |
| User feedback and adaptation | Strong | pins, dismissals, restores and dwell time become learned weights (`app/feedback/`); cards and the inspector say what moved; a reset | `spec/requests/feedback_spec.rb`, `spec/system/feedback_spec.rb`, `inspector_spec.rb`, `brief_factors_spec.rb` |

## Architecture (SPEC.md)

| Requirement | Rating | Notes |
|---|---|---|
| 1. Signals: command bar (Ctrl K), viewport class, device (touch or mouse), recent interactions, alert urgency, profile, posted to `POST /morph` | Strong | `morph_controller.js`, `suggest_controller.js`; `spec/requests/morph_spec.rb` |
| 2. Intent engine: rules first, LLM for free-form goals, validated as an IntentSpec, silent fallback | Partial | Groq behind `app/intent/llm_adapters.rb`. Every suggested goal is understood with no key (`intent_engine_spec.rb`). The rules tier is imperfect: 6 of 47 phrasings not fully right by rules alone (`docs/intent-engine.md`). |
| 3. Widget registry: a widget needs only its view and declaration | Strong | `layout_planner_spec.rb` "plans a widget registered in a spec with no change to the planner" |
| 4. Layout planner: pure, deterministic, scores, sizes, steps, reasons; no templates | Strong | `layout_planner_spec.rb` "determinism", "extensibility" |
| 5. Morph renderer: one grid, `startViewTransition`, a name per widget, instant without the API, container queries, Turbo Frames for data, widget library, one action back | Strong | `morph_spec.rb` (with and without `startViewTransition`) |
| 6. Feedback in PostgreSQL, a visibly different layout on the same goal, a reset | Strong | `spec/requests/feedback_spec.rb` |
| 7. Inspector, "Why this layout" | Strong | `spec/system/inspector_spec.rb`, `brief_factors_spec.rb` |

## Data and evidence

| Requirement | Rating | Checked by |
|---|---|---|
| Synthetic data from `db/seeds.rb` with a fixed seed, labelled in the app | Strong | the "Demo data" label on every page, the home page's "What is real and what is not" |
| One planted incident with a real root cause | Strong | `spec/models/incident_spec.rb` |
| A task timer comparing the static dashboard with the morphed one, every run stored, nothing hard-coded | Strong | `spec/system/states_and_timer_spec.rb`; the home page shows only the visitor's own runs (`spec/requests/home_spec.rb`) |

## Rules that can disqualify

| Rule | Rating | How it is kept |
|---|---|---|
| Original code | Strong | written for this project; no code from other entries |
| No fabricated results; synthetic data labelled; measurements from instrumentation; simulations say so on screen | Strong | frame rates from `script/morph_capture.rb`, timer runs from real clicks, rules-tier accuracy from the spec suite; the alert and the controls are labelled simulated |
| Explainable implementation | Strong | plain Ruby and Stimulus, comments on non-obvious logic, `docs/*.md` |
| Third-party libraries, APIs and models disclosed | Strong | README, "Third-party and AI disclosure" |

## Definition of done

| Item | Rating | Notes |
|---|---|---|
| RuboCop, RSpec, Brakeman and the asset build pass | Strong | the full suite on Chrome 157 |
| Every suggested goal works with the LLM key removed | Strong | `intent_engine_spec.rb` |
| Usable at 390 px, by keyboard alone, with reduced motion on | Strong | `phone_and_profiles_spec.rb`, `keyboard_spec.rb`, `home_spec.rb`, `command_bar_layout_spec.rb` |
| axe finds no violations in every profile and both themes | Strong | `accessibility_spec.rb`. Automated checks only: no claim of conformance. |
| Planner specs: three goals, a free-form goal, feedback, every profile, every viewport and device | Strong | `layout_planner_spec.rb`, `plan_factors_spec.rb` |
| README sections in the rules' order, the six-outputs table, the disclosure | Strong | `README.md` |

## Limits and gaps

- **The live demo sleeps when idle.** It is at
  <https://morph-gj06.onrender.com/>, on a free hosting tier, so the first
  load after an idle spell can take up to a minute. (By design of the tier.)
- **Device is read from the browser's primary pointer.** A phone or tablet
  reports touch; a laptop with a touch screen and a trackpad reports a
  mouse, and is planned as one. In Chrome's device toolbar, choose a phone
  (which turns on touch) to see the phone plan. (Partial.)
- **Density's default change is modest on screen.** See the table above.
  (Strong in the inspector, plainer on screen.)
- **The rules tier** misses some phrasings (6 of 47 not fully right); the
  language-model tier needs a Groq key. The bar shows which tier answered
  and how sure it is. (Partial.)
- **Frame rates were measured without a GPU.** The hand-off from the home
  page runs at about 31 fps there, below the morph's 48, and at about 12 fps
  under a 4x CPU throttle, most of that in its first two frames
  (`docs/motion.md`). A real desktop browser has not been measured. The
  GIFs are of headless Chrome too. (Partial.)
- **No testing with assistive technology** (screen reader, magnifier, switch
  or voice control). The automated checks and keyboard specs are what was
  tested (`docs/accessibility.md`). (Partial.)
- **The cross-document hand-off** needs a browser with cross-document view
  transitions; elsewhere the dashboard simply loads. (By design.)
