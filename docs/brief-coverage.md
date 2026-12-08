# Brief coverage

What the SNH'26 brief (SNH-WD-02, "WebMorph") and this project's spec
(`SPEC.md`) ask for, and where each one is, with the check that shows it.
Checked on 8 December 2026 on the `homepage` branch.

- **Covered**: built, and a spec or a measurement in the repository checks it.
- **Partly**: built, with a limit stated here.
- **Not covered**: missing.

Every spec named below runs in the full suite (`bin/rspec`, 589 examples on
Chrome 157), together with RuboCop, Brakeman and the asset build.

## The six expected outputs

| Output | Status | Where | Checked by |
|---|---|---|---|
| Intent detection | Covered | `app/intent/` (rules tier, optional Groq tier, alert intent), `app/feedback/suggestion_detector.rb` (inferred from activity) | `spec/intent/*`, `spec/system/inferred_spec.rb`, `spec/fixtures/goal_phrasings.yml` (47 phrasings) |
| Dynamic UI generation | Covered | `app/planner/layout_planner.rb`, `app/planner/control_planner.rb` | `spec/planner/layout_planner_spec.rb` (no widget id in the source, no templates), `spec/planner/control_planner_spec.rb` |
| Component prioritization | Covered | scoring, budget, sizes and parking in `LayoutPlanner`; widget declarations in `app/dashboard/widgets/*.rb` | `layout_planner_spec.rb` "scoring", "feedback inputs" |
| Task-specific navigation | Covered | steps from widget stages, stepper, step headings, one step at a time on phones | `layout_planner_spec.rb` "the stepped flow", `spec/system/phone_and_profiles_spec.rb` |
| Real-time interface transformation | Covered | the morph, return, goal-to-goal and alert morphs (`morph_controller.js`); the hand-off from the home page (`layouts/_head.html.erb`) | `spec/system/morph_spec.rb`, `choreography_spec.rb`, `home_spec.rb`; frame rates in `docs/motion.md` |
| User feedback and adaptation | Covered | pins, dismissals, restores and dwell time become learned weights (`app/feedback/`); the inspector explains every score | `spec/requests/feedback_spec.rb` (a different plan after feedback), `spec/system/feedback_spec.rb`, `inspector_spec.rb` |

## "Not merely responsive": what changes with the goal

The brief asks for six things to change with inferred intent, not just
with the window's width.

| Changes | Status | How | Checked by |
|---|---|---|---|
| Information hierarchy | Covered | the best-scoring widget leads each step at its largest size; the rest follow by score | `layout_planner_spec.rb` "puts each step's lead widget first" |
| Component arrangement | Covered | one grid, packed per plan; parked widgets go to the library | `layout_planner_spec.rb` "grid invariants", "row fill" |
| Navigation | Covered | each goal's own steps; the stepper and Next and Previous | `layout_planner_spec.rb` "other goals" (three scripted goals lay out differently) |
| Interaction sequence | Covered | the order of steps follows the task's flow (symptom, cause, context, action for an investigation); simplified gives the answer first | `layout_planner_spec.rb` "orders the steps...", "gives simplified the answer first" |
| Density | Covered | density per profile and viewport (compact, comfortable, spacious) | `layout_planner_spec.rb` "accessibility profiles" |
| Controls | Covered | `ControlPlanner` chooses the simulated controls each goal gets, by task, entities and urgency; the size of every control follows the profile | `control_planner_spec.rb`, `spec/system/controls_spec.rb`, `phone_and_profiles_spec.rb` (larger targets) |

## Architecture (SPEC.md)

| Requirement | Status | Notes |
|---|---|---|
| 1. Signals: command bar (Ctrl K), viewport class, recent interactions, alert urgency, profile, posted to `POST /morph` | Covered | `morph_controller.js`, `suggest_controller.js`; `spec/requests/morph_spec.rb` |
| 2. Intent engine: rules first, LLM for free-form goals, validated as an IntentSpec, silent fallback | Covered | Groq behind `app/intent/llm_adapters.rb`. Every suggested goal is understood with no key (`intent_engine_spec.rb`). The rules tier is imperfect: 6 of 47 phrasings not fully right by rules alone (`docs/intent-engine.md`). |
| 3. Widget registry: a widget needs only its view and declaration | Covered | `layout_planner_spec.rb` "plans a widget registered in a spec with no change to the planner" |
| 4. Layout planner: pure, deterministic, scores, sizes, steps, reasons; no templates | Covered | `layout_planner_spec.rb` "determinism", "extensibility" |
| 5. Morph renderer: one grid, `startViewTransition`, a name per widget, instant without the API, container queries, Turbo Frames for data, widget library, one action back | Covered | `morph_spec.rb` (with and without `startViewTransition`); `failed_transactions` loads its expanded variant through a frame (`frame_sizes`) |
| 6. Feedback in PostgreSQL, a visibly different layout on the same goal, a reset | Covered | `spec/requests/feedback_spec.rb` |
| 7. Inspector, "Why this layout" | Covered | `spec/system/inspector_spec.rb` |

## Signals beyond typing

| Requirement | Status | Checked by |
|---|---|---|
| A seeded alert, triggered by a control labelled as a simulation, morphs toward investigation without typing, with an undo | Covered | `spec/system/inferred_spec.rb`, `spec/requests/inferred_and_profile_spec.rb` |
| At phone width the same intent becomes one step at a time | Covered | `phone_and_profiles_spec.rb` |
| Accessibility profiles change hierarchy, density, control size and step order, not just font size; `prefers-reduced-motion` honoured by default | Covered | `layout_planner_spec.rb` "accessibility profiles", `phone_and_profiles_spec.rb`, `home_spec.rb` (still scene and no hand-off) |

## Data and evidence

| Requirement | Status | Checked by |
|---|---|---|
| Synthetic data from `db/seeds.rb` with a fixed seed, labelled in the app | Covered | the "Demo data" label on every page, the home page's "What is real and what is not" |
| One planted incident with a real root cause | Covered | `spec/models/incident_spec.rb` |
| A task timer comparing the static dashboard with the morphed one, every run stored, nothing hard-coded | Covered | `spec/system/states_and_timer_spec.rb`; the home page shows only the visitor's own runs (`spec/requests/home_spec.rb`) |

## Rules that can disqualify

| Rule | Status | How it is kept |
|---|---|---|
| Original code | Covered | written for this project; no code from other entries |
| No fabricated results; synthetic data labelled; measurements from instrumentation; simulations say so on screen | Covered | frame rates from `script/morph_capture.rb`, timer runs from real clicks, rules-tier accuracy from the spec suite; the alert and the controls are labelled simulated, and a control's finished state says "nothing was sent and no data changed" |
| Explainable implementation | Covered | plain Ruby and Stimulus, comments on non-obvious logic, `docs/*.md` |
| Third-party libraries, APIs and models disclosed | Covered | README, "Third-party and AI disclosure" |

## Definition of done

| Item | Status | Notes |
|---|---|---|
| RuboCop, RSpec and the asset build pass | Covered | and Brakeman: no warnings |
| Every suggested goal works with the LLM key removed | Covered | `intent_engine_spec.rb` |
| Usable at 390 px, by keyboard alone, with reduced motion on | Covered | `phone_and_profiles_spec.rb`, `keyboard_spec.rb`, `home_spec.rb` (390 px, no sideways scroll) |
| axe finds no violations in every profile and both themes | Covered | `accessibility_spec.rb`: dashboard, flagship workspace, inspector and home page, five profiles by two themes, and a finished simulated control. Automated checks only: no claim of conformance. |
| Planner specs: three goals, a free-form goal, feedback, every profile, every viewport | Covered | `layout_planner_spec.rb` |
| README sections in the rules' order, the six-outputs table, the disclosure | Covered | `README.md` |

## Limits and gaps

- **Live demo URL.** The README still has a placeholder: the Render deploy
  has not been confirmed. (Not covered until it is.)
- **Captures.** `docs/screenshots/hero-handoff-full-speed.gif` still shows
  the earlier in-page hero, not the hand-off from the home page. New frames
  are captured (`tmp/morph-frames/`); turning them into GIFs needs Pillow,
  which is not installed on the machine used. (Partly.)
- **Frame rates were measured without a GPU.** The hand-off from the home
  page runs at 32 fps there (25 throttled), below the morph's 47
  (`docs/motion.md`). A real desktop browser has not been measured. (Partly.)
- **The rules tier** misses some phrasings (6 of 47 not fully right); the
  language-model tier needs a Groq key. The bar shows which tier answered
  and how sure it is. (Partly.)
- **No testing with assistive technology** (screen reader, magnifier, switch
  or voice control). The automated checks and keyboard specs are what was
  tested (`docs/accessibility.md`). (Partly.)
- **The cross-document hand-off** needs a browser with cross-document view
  transitions; elsewhere the dashboard simply loads. (By design.)
- **This branch is not on `main`.** Everything above from the redesign (the
  overview and library, the home page, the hand-off, the simulated
  controls) is on `homepage` only.
