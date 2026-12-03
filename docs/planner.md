# The layout planner

`LayoutPlanner.plan` turns "what the user is trying to do" into "where every
widget goes". It is a pure function: the same inputs always give the same
plan, and it never touches the database, the clock or a random number.

```
IntentSpec + widget registry + viewport            ->   LayoutPlan
(+ learned weights, pins, dismissals, profile)          steps, placements, parked
```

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
  widgets first, then the best widget of each step, then the highest scores.
- Ties always go to the widget that comes first on the dashboard.
- Whatever is relevant but did not fit is parked with "restore it from the dock".

**3. Choose sizes.** The best widget in each step is *expanded*. The others
are *standard* if they score 0.7 or more, otherwise *compact*.

**4. Pack the grid.** Steps go down the page in order, each starting on a new
row. Inside a step, each widget takes the first gap it fits, reading left to
right, top to bottom. Desktop has 12 columns and uses the declared spans; on
tablet (6 columns) compact widgets take half the width and the rest take all
of it; on phone (1 column) everything is full width.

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
1. Failed transactions   failed_transactions   expanded  12x4   1.70
                         kpi_failed            standard   4x1   1.50
                         method_failure_rates  standard   3x2   1.50
2. Root cause            bank_hour_heatmap     expanded  12x3   1.70
                         bank_health           standard   4x2   1.60
                         failure_reasons       standard   3x2   1.30
3. Related events        alerts                expanded   6x3   1.70
                         events_feed           standard   4x3   1.35
                         merchant_impact       standard   4x2   1.30
4. Resolution            resolution_actions    expanded   6x3   1.25
```

Each placement carries a reason built from the same parts as its score, for
example: "Shows the failure rate for each bank in each hour. Central to
investigating; filtered to Kaveri Bank and UPI, the bank and payment method in
your goal; raised because the goal is urgent; the main view for this step".

The same goal on a phone keeps the same four steps with a budget of 6, one
column wide. With no intent at all the planner returns the default plan: all
20 widgets at their default sizes in dashboard order, which a browser spec
checks against the positions the page really renders.

## Feedback inputs

Three inputs are wired in and empty until the feedback task: learned weights
(the soft signal, multiplying the score), pins (always placed) and dismissals
(always parked, with the reason "You dismissed this for this kind of task").
All three are stored per task type, so feedback on an investigation does not
disturb a settlement report. The accessibility profile is accepted and carried
into the plan; what each profile changes is defined in Task 6.

## POST /morph

```
POST /morph
{ "intent": { "task_type": "investigate", "entities": { "banks": ["kaveri"] },
              "urgency": "high", "confidence": 1.0, "source": "rules" },
  "viewport": "desktop" }
```

returns the LayoutPlan as JSON (`steps`, `placements`, `parked`, plus
`viewport`, `columns`, `density`, `profile` and the intent). `"intent": null`
returns the default plan. Invalid input returns 422 with every problem listed
under `errors`.
