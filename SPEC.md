# Morph: an interface that reconfigures around user intent

This file is the project spec. Read it fully before doing any task.

## Context

I'm entering a solo hackathon: SNH'26, web track, problem SNH-WD-02 "WebMorph".
Submission is due 6 December 2026, so features must be finished by the night of
5 December. Judges do not see a live pitch. They score from a screen recording
of at most five minutes, a slide deck, and this repository. The app has to look
excellent on video, and the code has to show real engineering to a reader.

Judging weights: technical implementation 25%, innovation 20%, problem solving
and impact 20%, user experience 15%, scalability 10%, presentation 10%.

The brief requires a working app that demonstrates all six of these: intent
detection, dynamic UI generation, component prioritization, task-specific
navigation, real-time interface transformation, and user feedback and
adaptation. It says the UI must not merely resize responsively. It must change
information hierarchy, component arrangement, navigation, interaction sequence,
density and controls, based on inferred task intent.

## Rules that constrain the build

These come from the hackathon's Official Rules and can get me disqualified.

- All code must be original. Do not copy from other WebMorph or SNH'26 repos.
- No fabricated results or demonstrations. Synthetic data must be labelled as
  synthetic in the UI and the README. Any number shown as a measurement must
  come from real instrumentation. Anything simulated must say so on screen.
- I must be able to explain the implementation, so prefer plain, readable Ruby
  and JavaScript over clever abstractions, and comment non-obvious logic.
- Significant third-party libraries, APIs and models must be disclosed.

## Stack

I am most comfortable with Ruby on Rails and plain JavaScript, so use those.

- Current stable Ruby on Rails with PostgreSQL.
- Hotwire: Turbo and Stimulus. No React, no Vue, no SPA framework.
- JavaScript bundled with esbuild through jsbundling-rails, managed with Yarn.
- Tailwind CSS.
- RSpec for unit and request specs, Capybara for a few system specs, RuboCop.
- Check each library's current documentation instead of relying on memory.

## Product

A payments operations console. By default it shows a dense dashboard of about
20 widgets. When the user states a goal, or the app infers one, the same
widgets move, resize and park themselves into a task-specific workspace with
its own step navigation.

The flagship goal comes from the brief: "Investigate today's failed
transactions" becomes Failed transactions, then Root cause, then Related
events, then Resolution. Also support a settlement-report goal and a
single-merchant refund goal, and produce a sensible layout for free-form goals
that were never scripted.

No login wall. An anonymous visitor cookie identifies the user. On first load,
suggested goals appear as chips so a stranger sees a morph within a minute.

## Architecture

Everything that decides lives in Ruby on the server, where it can be tested.
The browser collects signals and animates the result.

1. Signals (Stimulus). A command bar on Cmd/Ctrl+K for typed goals, the
   viewport class, recent interactions, an urgency flag when an alert fires,
   and the chosen accessibility profile. These are posted to `POST /morph`.

2. Intent engine (Ruby). Two tiers behind one interface. A rules classifier
   runs first and needs no network or API key. An LLM classifier handles
   free-form goals and must return data that validates as an IntentSpec:
   task type (investigate, report, resolve, compare, monitor), entities, time
   range, urgency, confidence, and source (rules, llm, or inferred). If the LLM
   call fails, times out, returns invalid data, or no key is set, fall back to
   rules without an error on screen. Keep the provider behind a small adapter
   and ask me which provider key I have before wiring it.

3. Widget registry (Ruby). Every widget declares the task types and entities
   it serves, the data it needs, and its size variants. Adding a widget must
   need only its view and this declaration.

4. Layout planner (Ruby). A pure, deterministic function from IntentSpec,
   registry, viewport class, learned weights and accessibility profile to a
   LayoutPlan. It scores every widget, selects what fits, assigns size
   variants and density, builds the step navigation, and records a reason for
   each widget it promotes or parks. The LLM never generates UI or layout.
   Do not implement this as a lookup of hand-written templates per intent.
   Computed layout is my main technical differentiator, because the competing
   entry I studied picks between five fixed templates.

5. Morph renderer (Stimulus and CSS). All widgets are server-rendered into one
   CSS grid. The controller applies a LayoutPlan by changing grid placement and
   size-variant attributes inside `document.startViewTransition`, with a unique
   `view-transition-name` per widget so each one travels to its new position.
   Feature-detect the API and apply the plan instantly where it is missing.
   Widget content adapts to its size variant with container queries. Variants
   that need more data load it through Turbo Frames. Parked widgets collapse
   into the widget library in the sidebar (a drawer on phones), grouped by
   area, which the user can restore them from. One action returns to the
   dashboard.

6. Feedback (Rails and PostgreSQL). Pin, dismiss, restore-from-library and dwell
   time adjust per-intent widget weights stored against the visitor. Running
   the same goal again after feedback must give a visibly different layout.
   Include a reset.

7. Inspector drawer, "Why this layout". Shows the detected intent, confidence,
   which tier answered, and each widget's score and reason.

## Signals beyond typing

- A seeded alert, triggered by a control clearly labelled as a simulation,
  morphs the layout toward investigation without any typing, with an undo.
- At phone width the same intent becomes a one-step-at-a-time flow.
- Accessibility profiles (low vision, keyboard-only, reduced motion,
  simplified) change hierarchy, density, control size and step order, not just
  font size. The organiser builds assistive technology, so this is a headline
  feature. Honour `prefers-reduced-motion` by default.

## Data

Synthetic only, created by `db/seeds.rb` with a fixed random seed so it is
reproducible: a few thousand transactions across UPI, cards and netbanking,
with merchants, issuer banks, failure reasons, refunds, settlements, alerts and
an events feed. Plant one discoverable incident, such as an issuer-bank outage
causing a half-hour spike of UPI timeouts, so the investigation reaches a real
root cause. Show a small "Synthetic demo data" label in the app.

## Evidence of impact

A task timer records clicks and seconds to reach the root cause on the static
dashboard and on the morphed one, stores each run, and shows the comparison in
the app. Never hard-code a result.

## Design direction

Stunning on video, and still a serious operations tool: not a generic AI
dashboard. (Revised twice: on 4 December 2026 from "dense and calm", and on
5 December 2026 to the merchant-dashboard look below.)

- **The look.** A polished Indian payment-gateway merchant dashboard: the
  conventions that category shares, with an identity of Morph's own. No other
  company's name, logo, colours, icons or screens are copied.
- **Shell.** A deep navy sidebar (collapsible to an icon rail, a drawer on
  small screens) with the mark, a command-bar trigger, the dashboard, the
  step navigation of the goal on screen, and the page's settings. A slim top
  bar with the command bar, the goal's tokens and the synthetic-data and
  demo-day labels. The grid sits on a light neutral canvas.
- **Palette.** Peacock (a blue-green) is the one primary, for actions and
  focus. Marigold is the highlight, never text on white. Green, red, amber
  and violet are reserved for status (success, failed, pending, held) and
  appear as pills with a text label. A matching dark theme.
- **Cards and data.** Widgets are white cards (raised from the canvas in
  dark mode) that lead with one large figure, then a muted label and a
  trend. Monospace only for payment references and UTRs; rupees with Indian
  digit grouping. Charts in the palette, with grid and labels quieter than
  the data, and a hover tooltip on the main charts.
- **Type.** Geist for the whole interface, with tabular numerals;
  JetBrains Mono for payment references and UTRs. Both self-hosted and
  disclosed.
- **The home page** at `/` says what Morph does in one line, with the
  command bar, the suggested goals and a miniature of the 20 widgets moving
  between layouts the planner really computed; then how it works, what is
  real and what is simulated, and the visitor's own task timer runs (none
  are ever shown that they did not make). The dashboard lives at `/app`;
  old `/?goal=` links redirect there. Choosing a goal is one continuous
  shot across the two pages (a cross-document view transition): the
  miniatures fly into the real widgets and the command bar glides into the
  top bar. About links back to the home page.
- **The morph** is the signature moment and is choreographed: widgets lift
  off the grid and travel with depth and shadow, land in step order, the
  steps appear, and parked widgets fly into the widget library. The return, a
  goal-to-goal change and the alert morph are choreographed the same way.
  The whole sequence stays under about 900ms and every movement shows where
  something went.
- **Limits.** No WebGL and no 3D, animation or chart library. Animations use
  transform and opacity only. The reduced-motion and simplified profiles, and
  `prefers-reduced-motion`, get a still home page, no hand-off, quick
  cross-fades and nothing else. The home page's scene pauses off screen, in
  a hidden tab and on request. Nothing animates while the user is typing. Controls are clickable
  as soon as they are visible. Screen readers hear only final values.
  Details and measured frame rates: `docs/motion.md`.

## Tasks

Do one task per session, commit at the end, and report what works, what does
not, and anything you cut.

1. Scaffold, data model, seeds, the 20 widgets, and the static dashboard.
2. Widget registry and layout planner with specs, driven by a hard-coded
   IntentSpec, exposed through `POST /morph`.
3. Morph renderer for the flagship goal, dock, and return-to-dashboard.
4. Intent engine: rules tier, command bar, then the LLM tier.
5. Feedback and adaptation, then the inspector.
6. Alert-driven morph, phone flow, accessibility profiles.
7. Task timer, polish, error and empty states, README, Dockerfile.

## Definition of done

- RuboCop, RSpec and the asset build all pass.
- Every suggested goal works with the LLM key removed.
- Usable at 390px width, by keyboard alone, and with reduced motion on.
- Planner specs cover the three goals, a free-form goal, feedback changing the
  output, each accessibility profile, and each viewport class.
- The README covers, in this order because the rules list them: the problem,
  target users, the solution, key features, technical implementation with an
  architecture diagram, technologies used, how to run the working demo, and
  potential impact. It also has a table mapping the six expected outputs to
  features and files, and a "Third-party and AI disclosure" section.
