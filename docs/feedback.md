# Feedback and adaptation

Morph learns from what each visitor does, and the same goal then gives them a
different layout. Everything learned is stored per visitor and per task type,
and fed into the layout planner as plain inputs (`docs/planner.md`).

## Who is a visitor

There is no login and no personal data. A visitor is a random token in a
signed cookie (`visitor_id`); the `visitors` table holds only that token. A
row is created the first time a visitor gives feedback.

## What changes a widget's learned weight

Each widget has one weight per visitor and task type. It starts at 1.0 and
multiplies the widget's score.

| What the visitor does | Weight | Hard effect |
|---|---|---|
| Pins a widget | +0.15 | Always placed for this task type |
| Restores a widget from the widget library | +0.15 | Counts as a pin |
| Dismisses a widget | -0.15 | Always parked for this task type |
| Looks at a widget for 10 seconds or more | +0.05, once per widget each time a goal runs | None |

- A pin or dismissal is a switch that can be undone (unpin, or restore from
  the widget library). With no goal, the dashboard keeps its own pins and
  dismissals, separate from every task type's; they decide what is shown
  beside the overview, never which widgets make up the overview itself. The weight change is the lasting memory: unpin a widget and it
  still ranks a little higher than before.
- Dwell alone can add at most **+0.2** in total to a widget's weight for a
  task type. Beyond that only pins and restores raise it.
- After every change the weight is clamped to **0.5 to 1.5**. The planner
  clamps again when it reads a weight.

The arithmetic is `FeedbackRules` (pure); `FeedbackRecorder` applies it to
the stored rows and writes the log.

### Worked example

Goal: "Investigate today's failed transactions". "Latency p50 / p95" has task
fit 0.8, so it scores 0.80 and is parked for lack of room.

1. Restored from the widget library: pinned, weight 1.00 -> 1.15, score 0.8 x 1.15 = 0.92.
2. Read for over 10 seconds on each of the next two runs: 1.15 -> 1.20 -> 1.25,
   score 1.00.
3. Unpinned: at 1.00 it outranks the widgets scoring 0.90, so it stays on
   merit. Its note reads "Brought in because you have found it useful for
   investigations".

## Dwell time, measured honestly

The browser counts seconds per placed widget, and a widget's clock runs only
while all of these hold:

- at least half of the widget is on screen (IntersectionObserver);
- the tab is visible;
- the visitor moved, scrolled, clicked or typed in the last 30 seconds.

It stops at 60 seconds per widget per run. The server clamps again to 60 and
awards one step per widget per run, however often the browser reports. An
idle tab therefore teaches nothing.

## Saying so on screen

When a visitor's own feedback changes where a widget sits, the planner
compares the plan with the one the same goal gives with no feedback and adds
a note: "Brought in because you pinned it for investigations", "Moved up
because you have found it useful for investigations", "Moved down because you
dismissed it before for investigations". A widget that lost its place to
those gets "Parked to make room for widgets you pinned or found useful".
Widgets that merely shifted along stay quiet. The note leads the widget's
reason, and shows as a small label on the widget.

## The inspector ("Why this layout")

Opened with the button in the bar or Ctrl+I (Cmd+I). It shows the goal, what
was understood, which tier answered and how sure it was, what changed from
the previous layout, and then every widget: its score, the score's four parts
(task fit, entity match, urgency boost, learned weight), its step and its
reason. Parked widgets are listed with why. The numbers are read straight
from the plan the server sent, so they are the planner's own.

## Reset

"Reset what Morph has learned" (in the inspector, with a confirmation) deletes
the visitor's pins, dismissals, weights and interaction log. The visitor row
itself stays, so anything else stored against the visitor, such as the task
timer runs of Task 7, survives a reset.

## Endpoints

| | |
|---|---|
| `POST /feedback` | `feedback_action` pin, unpin, restore, dismiss (with `task_type`, `widget_id`) or token_edit |
| `POST /feedback/dwell` | `task_type`, `run`, `widgets: { id: seconds }` |
| `DELETE /feedback` | reset |

These write, so they keep CSRF protection (the page sends its token),
validate every field and are rate limited to 120 requests a minute per
visitor. `POST /morph` only reads the stored feedback.
