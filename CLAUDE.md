# CLAUDE.md

**Read `SPEC.md` in full before doing anything.** It is the project spec: the
hackathon rules that constrain the build, the stack, the architecture and the
seven tasks. Work on one task per session, commit and push at the end, and
report what works, what does not, and anything cut.

## Commands

All commands run from the repo root. Development happens in WSL2 Ubuntu
(Ruby via rvm, Node 24 in `~/.local/node`, PostgreSQL on the local socket).

| Task | Command |
|---|---|
| Set up from a clean clone (gems, Yarn packages, JS/CSS build, databases, demo seed) | `bin/setup --skip-server` |
| Run the app (Rails + esbuild + Tailwind watchers) on http://localhost:3000 | `bin/dev` |
| Re-seed the synthetic demo data (replaces it) | `bin/rails db:seed` |
| Pin the demo day while seeding | `DEMO_DAY=2026-12-05 bin/rails db:seed` |
| Run all specs (model, request, helper, chart, system) | `bundle exec rspec` |
| Run one spec file | `bundle exec rspec spec/models/incident_spec.rb` |
| Lint | `bin/rubocop` (autocorrect: `bin/rubocop -a`) |
| Print a layout plan as a table | `bin/rails "planner:show[investigate_kaveri,desktop]"` (names: `bin/rails planner:samples`) |
| Security scan | `bin/brakeman --no-pager` |
| Measure rules-tier accuracy on the phrasing fixture | `bin/rails intent:accuracy` |
| See how the engine reads one goal | `bin/rails "intent:explain[why is kaveri upi failing]"` |
| Build assets once | `yarn build && yarn build:css` |
| Capture the flagship morph screenshots (needs `bin/dev` running) | `bundle exec ruby script/screenshots.rb` |
| Capture each profile and the phone flow (needs `bin/dev` running) | `bundle exec ruby script/profile_screenshots.rb` |
| Measure the morph's frame rate and capture it (needs `bin/dev` running) | `bundle exec ruby script/morph_capture.rb`, then `python script/assemble_capture.py tmp/morph-frames docs/screenshots` |
| Production image | `docker build -t morph .` |
| Deploy | Render Blueprint in `render.yaml`; see `docs/deploy.md` |

System specs drive headless Chrome (`/usr/bin/google-chrome`) through Selenium.

**Run browser specs on Chrome 157: `SE_BROWSER_VERSION=157 bundle exec rspec`.**
Between examples Capybara 3.40.0 clears the browser's storage with a
DevTools call for the origin `*`, and Chrome 158 and later reject it
(`invalid argument: * is not a valid URL`). The theme, the hero cookie and
stored feedback then leak from one example into the next: on Chrome 158 the
suite had 169 failures, all in `spec/system`, and none on Chrome 157. The
variable makes Selenium Manager download Chrome for Testing 157 into
`~/.cache/selenium` and use it for that run; nothing in the repo changes.
Drop this once a Capybara release that handles newer Chrome is in
`Gemfile.lock`.

## Map of the code

- `lib/demo_data/generator.rb`: the seeded, reproducible synthetic dataset and
  the planted incident (Kaveri Bank UPI timeouts, 11:40 to 12:10 IST).
- `app/models/demo.rb`: `Demo.today` / `Demo.now`. "Today" in the app is the
  demo day pinned by the data, never the wall clock.
- `app/dashboard/dashboard_context.rb`: what widget queries run against (time
  window plus entity filters). An IntentSpec will build one in later tasks.
- `app/dashboard/widgets/*.rb`: one class per widget. `declare` holds the
  metadata the layout planner reads (purpose, task affinities, stage,
  entities, tables read, size variants); `load` returns the partial's locals.
  `Widgets::Registry` discovers the classes and is validated at boot.
- `app/planner/`: `IntentSpec` (validated intent), `LayoutPlanner` (pure
  function: intent + registry + viewport + feedback inputs -> `LayoutPlan`),
  `SampleIntents` (hard-coded intents until the intent engine exists) and
  `EntityLabels` (the database lookup that runs before planning).
  `docs/planner.md` explains the algorithm with a worked example.
- `app/intent/`: the intent engine. `RulesClassifier` (pure, first tier),
  `LlmClassifier` + `LlmAdapters::Groq` (second tier, only with
  `GROQ_API_KEY`), `IntentEngine` (hand-over, cache, rate limit) and
  `EntityCatalog` (every name either tier may recognise). See
  `docs/intent-engine.md`.
- `app/controllers/morph_controller.rb`: `POST /morph`. Takes typed `goal`
  text (through the intent engine) or an edited `intent`, plus a viewport and
  optional pinned / dismissed widget ids. Returns LayoutPlan JSON with an
  `engine` key saying which tier answered; 422 with `errors` for bad input.
- `app/javascript/controllers/morph_controller.js`: the morph renderer. It
  fetches a plan and copies it onto the page inside
  `document.startViewTransition`: grid positions, sizes, DOM order, step
  headings, stepper and dock. It decides nothing itself.
- `app/feedback/` and `app/controllers/feedback_controller.rb`: what a visitor
  teaches Morph. `FeedbackRules` (pure arithmetic for learned weights),
  `FeedbackRecorder` (stores and logs), models `Visitor`, `WidgetFeedback`,
  `Interaction`. Every plan reads the visitor's stored pins, dismissals and
  weights. See `docs/feedback.md`.
- `app/intent/alert_intent.rb` and `app/feedback/suggestion_detector.rb`: the
  two sources of inferred intent (an alert; recent activity). Both pure.
  `LayoutPlanner::PROFILE_RULES` holds what each accessibility profile
  changes in the plan. See `docs/accessibility.md`.
- Motion: the choreography lives in `morph_controller.js` (`choreograph`,
  `fly`, `startLanding`, `countUp`, `clickThrough`, `settle`) and the
  "Design pass" block of `application.tailwind.css`. Rules that must hold:
  transform and opacity only; nothing but quick cross-fades when
  `data-motion="none"` or `prefers-reduced-motion`; a new morph calls
  `settle()` first so nothing is left half-done. See `docs/motion.md` and
  `spec/system/choreography_spec.rb`.
- Task timer: `TimerRun` (model, table `timer_runs`), `TimerRunsController`
  (`GET`/`POST /timer_runs`), `app/javascript/controllers/timer_controller.js`
  and `app/views/layouts/_timer.html.erb`. The browser measures seconds and
  clicks; the server checks the answer against the planted incident. Runs
  are per visitor, never seeded, and survive a feedback reset.
- Widget states: `Widgets::Base#state` (`:ready`, `:empty`, `:error`) and
  `app/views/widgets/_body.html.erb`, `_empty`, `_error`. Loading is the
  frame's `busy` attribute (stylesheet); a failed reload is handled by
  `frameFailed` in the morph controller. `layouts/_about.html.erb` is the
  about panel.
- The app shell: `app/views/dashboard/_sidebar.html.erb` (navy sidebar: mark,
  command trigger, Dashboard, the stepper, settings; an icon rail when
  `data-rail="collapsed"` on `<html>`, a drawer under 900px), the top bar
  (`.workspace-bar` in `show.html.erb`) and `_data_labels.html.erb`. Icons are
  Phosphor SVGs in `app/assets/icons`, inlined by `IconHelper#icon`; the mark
  is `app/views/shared/_mark.html.erb` and `public/favicon.svg`.
- The first-visit hero: `HeroScene` (`app/dashboard/hero_scene.rb`) turns the
  planner's plans for the dashboard and three sample goals into the
  miniature in `_hero_scene.html.erb`; the stylesheet animates it. The morph
  controller's hand-off (`rects({ scene })`, `collapseHero`, `replayIntro`)
  flies miniatures into real widgets. A cookie (`morph_hero`) keeps the hero
  collapsed; the command bar element moves between the hero slot and the
  top-bar slot. See `docs/motion.md` and `spec/system/hero_spec.rb`.
- `app/controllers/dashboard_controller.rb`: renders the dashboard, or with
  `?goal=<typed text>` runs the engine and renders that plan server-side
  (viewport class comes from the `morph_viewport` cookie the browser sets).
- `app/controllers/widgets_controller.rb`: `GET /widgets/:id?intent=<json>`,
  one widget body as a Turbo Frame for the intent's entities and time range.
- `app/views/widgets/_<id>.html.erb`: widget markup; `_frame` wraps every widget
  with its stable id, `data-size`, grid custom properties and dismiss button;
  `_body` is the Turbo Frame around the content.
- `app/views/dashboard/`: the page, plus the step heading, step button and
  dock chip partials. The same partials are rendered into `<template>` tags
  that the morph controller clones, so server and client markup cannot drift.
- `app/dashboard/charts/*.rb` + `app/views/charts/`: the four shared SVG chart
  pieces (Sparkline, Bars, Line, Heatmap). Widgets never draw their own SVG.
- `app/assets/stylesheets/application.tailwind.css`: design tokens, the grid,
  and the container queries that adapt widgets to their size.

## Rules that matter here

- Everything that decides lives in Ruby on the server; the browser collects
  signals and animates. The LLM never generates UI or layout.
- The planner stays pure (no database, clock or randomness) and must never
  name a widget id: no per-goal templates. Specs enforce both.
- The grid has two modes (`data-mode` on `#dashboard-grid`): `dashboard`
  lets CSS auto-place widgets from their spans; `intent` uses the plan's
  explicit `--col` / `--row`. Step headings occupy their own grid rows, which
  the plan accounts for (`Step#row`).
- Browser specs wait on `#dashboard-grid[data-state='idle']`; use the helpers
  in `spec/support/system.rb` (`choose_goal`, `measured_layout`).
- A profile removes content only when fewer, larger things help that user:
  keyboard-only and reduced motion must keep the default placements (a spec
  enforces it). OS preferences apply in every profile and never pick one.
- The plan, not the browser, says whether a goal is stepped and whether
  widgets may move (`flow`, `motion`).
- Inferred intent never surprises: an alert waits for a pause (or asks, in
  the ask-first profiles) and offers Undo; a suggestion is only an offer.
- Never claim conformance to an accessibility standard. Say what was tested.
- Write endpoints (`/feedback`, `/profile`, `/alerts/simulate`, `/timer_runs`) keep CSRF protection, validate input and are
  rate limited. `POST /morph` skips CSRF only because it changes nothing.
- "Reset what Morph has learned" must only delete feedback tables; other data
  stored against a visitor (timer runs) has to survive it. Never seed,
  fake or pre-fill a timer run: every row must be a run someone made.
- Features are frozen after Task 7, with one exception agreed for the
  `homepage` branch only (December 2026): the calm dashboard overview and
  its widget library, the home page at `/` with the dashboard moved to
  `/app` (`/?goal=` redirects there), the cross-document hand-off from `/`
  to `/app`, and intent-driven simulated controls and micro-interactions.
  Nothing else is added: the intent engine is unchanged, goal layouts are
  unchanged, and anything simulated says so on screen.
- Only `/` to `/app` gets the cross-document view transition, never in the
  reduced-motion or simplified profiles or under prefers-reduced-motion,
  and it animates transform and opacity only (see `layouts/_head.html.erb`).
- The rail threshold (1400px) and the sidebar width go together with the
  planner's desktop breakpoint (1100px of grid width): widening the sidebar
  or lowering the threshold would hand laptops the tablet plan.
- A dialog must not live inside the sidebar: on small screens the sidebar is
  a hidden drawer and would hide the dialog with it.
- The language model's output is only ever used as IntentSpec fields, after
  validation. The UI must say truthfully which tier answered. The API key
  lives in `.env` (git-ignored) and is never committed or logged.
- `spec/fixtures/goal_phrasings.yml` measures the rules tier. Never edit its
  labels to raise the accuracy figure.
- Production runs on ONE database (app tables plus Solid Cache); the
  container's entrypoint migrates and loads the demo data at start-up. Secrets
  (`RAILS_MASTER_KEY`, `GROQ_API_KEY`) are set in Render's dashboard, never
  committed.
- All data is synthetic and must be labelled as such in the UI and README. Any
  number shown as a measurement must come from real instrumentation; anything
  simulated must say so on screen.
- Prefer plain, readable Ruby and JavaScript; comment non-obvious logic.
- Disclose significant third-party libraries in the README.
- Commits carry no Co-Authored-By trailer.
