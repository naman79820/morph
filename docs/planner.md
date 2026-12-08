# The layout planner

`LayoutPlanner.plan` turns "what the user is trying to do" into "where every
widget goes". It is a pure function: the same inputs always give the same
plan, and it never touches the database, the clock or a random number.

```
IntentSpec + widget registry + viewport            ->   LayoutPlan
(+ learned weights, pins, dismissals, profile)          steps, placements, parked, controls
```

`controls` comes from `ControlPlanner` (`app/planner/control_planner.rb`),
pure in the same way: which simulated controls the goal gets, best first,
scored `task fit + 0.3 × entity match + urgency boost` (urgent goals only),
offered from 0.5 up and at most four, ties in catalogue order, each with
its reason. With no goal the dashboard gets the controls the open alerts
call for. The browser copies the choice and order onto the Resolution
actions widget, as it copies widget positions.

There are no templates. The planner never names a widget; it reads only what
each widget declares about itself (`app/dashboard/widgets/*.rb`): how well it
fits each task type, its stage, which entities it can filter by, its urgency
boost and its three sizes. A spec fails if a widget id ever appears in the
planner source.

Code: `app/planner/layout_planner.rb`. Try it:
`bin/rails "planner:show[investigate_kaveri,desktop]"`.

## The four moves

**1. Score every widget.**

> score = (task fit + 0.3 × entity match + urgency boost) × learned weight

- *Task fit* (0 to 1): what the widget declares for this task type.
- *Entity match* (0 to 1): the share of the entity kinds named in the goal
  (bank, merchant, payment method, failure reason) that the widget can filter by.
- *Urgency boost*: the widget's declared boost, added only when urgency is high.
- *Learned weight* (0.5 to 1.5, default 1): per widget and task type, from feedback.

**2. Select what fits.**

- Dismissed widgets are parked. Pinned widgets are always kept.
- A widget with task fit 0, or a score under 0.5, is parked as not needed.
- Then, up to the viewport's budget (desktop 10, tablet 8, phone 6): pinned
  widgets first, then the best widget of each step in the task's own flow,
  then the highest scores. Only the flow's steps are guaranteed a widget;
  any other step, and every step of a task type with no flow of its own,
  has to earn its place on score.
- Ties always go to the widget that comes first on the dashboard.
- Whatever is relevant but did not fit is parked with "Bring it back from the widget library".

**3. Choose sizes.** The best widget in each step is *expanded*. The others
are *standard* if they score 0.7 or more, otherwise *compact*.

**4. Pack the grid.** Steps go down the page in order. Each step first takes
one full-width row for its heading (the plan records it as the step's `row`).
Inside a step, each widget takes the first gap it fits, reading left to
right, top to bottom. Desktop has 12 columns and uses the declared spans; on
tablet (6 columns) compact widgets take half the width and the rest take all
of it; on phone (1 column) everything is full width.

**Then fill the rows.** First fit leaves gaps whenever spans do not add up to
the grid width: a 4-wide and a 3-wide widget leave 5 empty columns beside
them. So, within each step, widgets are stretched into the gaps:

1. Every widget, best first, grows right as far as it can, then left.
2. Every widget, best first, grows down as far as it can, then up, never
   past the step's own rows.
3. Repeat until nothing grows.

Widgets only ever grow, always in the same order, so the result is
deterministic. A spec checks every sample goal on every viewport, with each
widget pinned and each widget dismissed in turn (600 plans), and finds no
empty cell in any step. The full dashboard is not filled: it has to match
what the browser's own grid placement does with the declared spans.

## How stages become steps

Every widget declares one stage: overview, symptom, cause, context, action or
summary. One small table orders stages per task type:

| Task type | Stage order |
|---|---|
| investigate | symptom, cause, context, action |
| report | summary, overview, context |
| resolve | action, summary, context |
| anything else | the general order: symptom, cause, context, action, summary |

A step exists only if a selected widget belongs to it. Stages a task type does
not list are added after the listed ones in the general order, and overview
widgets (the headline numbers) join the first step unless the task type lists
overview itself. So a goal nobody scripted still gets steps: they come from
the stages of whichever widgets scored well.

Titles: cause is "Root cause", context "Related events", action "Resolution",
overview "At a glance". Symptom and summary steps take the title of their lead
widget, because the symptom of a refund problem is not the symptom of an outage.

## Worked example

Goal: "Why are Kaveri Bank UPI payments failing?", as an urgent investigation
that names one bank and one payment method, on desktop.

| Widget | Task fit | Entity match | Urgency boost | Score |
|---|---|---|---|---|
| Failures by bank and hour | 1.0 | filters by bank and method: 1 × 0.3 | 0.4 | **1.70** |
| Related events | 0.9 | filters by bank only: ½ × 0.3 | 0.3 | **1.35** |
| Refund queue | 0.4 | filters by neither: 0 | 0 | **0.40**, parked |

All 20 widgets are scored this way. Four are under 0.5 and are parked as "not
needed for investigating". The budget is 10: the best widget of each of the
four steps goes in first, then the next six by score. The remaining six are
parked as "relevant, but lower priority than the 10 shown".

```
                                                         declared  after fill
1. Failed transactions   failed_transactions   expanded   12x4      12x4   1.70
                         kpi_failed            standard    4x1       4x2   1.50
                         method_failure_rates  standard    3x2       8x2   1.50
2. Root cause            bank_hour_heatmap     expanded   12x3      12x3   1.70
                         bank_health           standard    4x2       4x2   1.60
                         failure_reasons       standard    3x2       8x2   1.30
3. Related events        alerts                expanded    6x3       6x3   1.70
                         events_feed           standard    4x3       6x3   1.35
                         merchant_impact       standard    4x2      12x2   1.30
4. Resolution            resolution_actions    expanded    6x3      12x3   1.25
```

In step 1 the 4-wide and 3-wide widgets left five columns empty, so the
second one grew right to 8 wide; the first was one row shorter than its
neighbour, so it grew down.

Each placement carries a reason built from the same parts as its score, for
example: "Shows the failure rate for each bank in each hour. Central to
investigating; filtered to Kaveri Bank and UPI, the bank and payment method in
your goal; raised because the goal is urgent; the main view for this step".

The same goal on a phone keeps the same four steps with a budget of 6, one
column wide.

## The dashboard with no goal

With no intent the planner returns the default plan: a calm overview, not
all 20 widgets at once. Every widget is scored by how well it serves
keeping watch (its `monitor` fit). The four headline figures lead, then the
best scores, up to the overview budget (8; 6 in the low vision and
simplified profiles). On desktop that is the four KPI tiles, payments over
time with alerts beside it, then issuer bank health and failure rate by
method. The other 12 are parked in the widget library with the reason
"Hidden to keep the overview calm".

Pin, dismiss and restore work here too, recorded under the dashboard's own
feedback scope: a widget brought back from the library is shown after the
overview, and one moved to the library is parked. Neither changes which
widgets make up the overview.

On the dashboard a widget takes its declared *dashboard span* (for example,
payments over time is 8x3 there, with alerts 4x3 beside it, and 12x3 when
expanded in a goal), and the plan packs the
widgets the way the browser's grid does (`grid-auto-flow: dense`, no heading
row, no growing), so a browser spec can check the plan against the positions
the page really renders. Goal layouts do not use dashboard spans: every
sample goal on every viewport gives the same placements as before they were
added.

## Profiles, the stepped flow and motion

The accessibility profile and the viewport adjust the four moves, through one
table (`PROFILE_RULES`): the widget budget, the smallest size a widget may be
given, the density, which steps there are, and whether the goal is shown one
step at a time. The plan states the result as `flow` (`scroll` or `stepped`)
and `motion` (`move` or `none`); the browser does not decide either.

- Default: stepped on phones only. A phone is a narrow viewport used by
  touch (the `device` input, from the browser's `pointer: coarse`); a
  desktop window just as narrow keeps every step in one scroll. When the
  device is not given, a phone-sized viewport is taken as touch. In a
  stepped plan each step's rows are numbered from 1, heading first,
  because only one step is on screen.
- Density: comfortable on the overview, compact in a goal's workspace,
  spacious for low vision and simplified.

Every plan also carries `factors` (`app/planner/plan_factors.rb`): task,
urgency, screen, device, history, profile and density, each with what it
changed, which "Why this layout" shows first.
- Low vision: fewer, larger widgets, none compact, one step at a time.
- Simplified: at most five widgets, only the task's own flow without the
  context stage, and the cause before the symptom.
- Keyboard-only and reduced motion: exactly the default placements.

`docs/accessibility.md` has the full table and the principle behind it.

## Feedback inputs

Learned weights (the soft signal, multiplying the score), pins (always
placed) and dismissals (always parked, with the reason "You dismissed this
for this kind of task") are stored per visitor and passed in on every plan;
`docs/feedback.md` explains how they are earned. All three apply per task
type, so feedback on an investigation does not disturb a settlement report.

When any feedback is present the planner also computes the plan without it
and compares the two. A widget whose own feedback changed its place gets a
`feedback_note`, such as "Moved up because you pinned it for investigations",
which also leads its reason. Each placement and parked entry carries `parts`
(task fit, entity match, urgency boost, learned weight), so the inspector can
show how every score was reached. The accessibility profile is accepted and carried
into the plan; what each profile changes is defined in Task 6.

## POST /morph

```
POST /morph
{ "intent": { "task_type": "investigate", "entities": { "banks": ["kaveri"] },
              "urgency": "high", "confidence": 1.0, "source": "rules" },
  "viewport": "desktop", "pinned": [], "dismissed": ["retry_recovery"] }
```

returns the LayoutPlan as JSON (`steps`, `placements`, `parked`, plus
`viewport`, `columns`, `rows`, `density`, `profile` and the intent). `"intent": null`
returns the default plan. Invalid input returns 422 with every problem listed
under `errors`.
