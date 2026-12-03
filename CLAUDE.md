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
| Build assets once | `yarn build && yarn build:css` |
| Production image | `docker build -t morph .` |

System specs drive headless Chrome (`/usr/bin/google-chrome`) through Selenium.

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
- `app/controllers/morph_controller.rb`: `POST /morph`, IntentSpec JSON plus a
  viewport in, LayoutPlan JSON out, 422 with `errors` for bad input.
- `app/views/widgets/_<id>.html.erb`: widget markup; `_frame` wraps every widget
  with its stable id, `data-size` and grid span custom properties.
- `app/dashboard/charts/*.rb` + `app/views/charts/`: the four shared SVG chart
  pieces (Sparkline, Bars, Line, Heatmap). Widgets never draw their own SVG.
- `app/assets/stylesheets/application.tailwind.css`: design tokens, the grid,
  and the container queries that adapt widgets to their size.

## Rules that matter here

- Everything that decides lives in Ruby on the server; the browser collects
  signals and animates. The LLM never generates UI or layout.
- The planner stays pure (no database, clock or randomness) and must never
  name a widget id: no per-goal templates. Specs enforce both.
- All data is synthetic and must be labelled as such in the UI and README. Any
  number shown as a measurement must come from real instrumentation; anything
  simulated must say so on screen.
- Prefer plain, readable Ruby and JavaScript; comment non-obvious logic.
- Disclose significant third-party libraries in the README.
- Commits carry no Co-Authored-By trailer.
