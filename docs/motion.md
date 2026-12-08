# Motion

How the morph moves, the rules it keeps, and what was measured. The code is
in `app/javascript/controllers/morph_controller.js` (`choreograph`, `fly`,
`startLanding`, `countUp`, `clickThrough`, `settle`) and the "Design pass"
block of `app/assets/stylesheets/application.tailwind.css`. No animation or
3D library is used: only the browser's View Transitions API, the Web
Animations API and CSS.

A full-speed capture of the flagship morph and the return is in
`docs/screenshots/morph-full-speed.gif`, with stills of each in
`morph-stills-morph.png` and `morph-stills-return.png`.

## The sequence

The same choreography runs for a typed goal, a goal-to-goal change, the
alert morph and the return to the dashboard.

1. **Understood.** A line sweeps under the command bar and the tokens and
   steps appear one after another.
2. **The old layout recedes.** The page behind fades and shrinks very
   slightly (220 ms).
3. **Widgets travel.** Each widget that is on screen before or after flies
   the real path from its old box to its new one in 400 ms, even when one end
   is past the edge of the window: a widget from below the fold flies up into
   view, and one moving below the fold flies down out of it. On the way it
   lifts 70px towards the viewer with a small tilt and a deeper shadow. Steps leave
   40 ms apart and widgets within a step 15 ms apart, capped at 160 ms, so
   they land in step order.
4. **Parked widgets fly into the widget library**, shrinking into their own
   entry in the sidebar (340 ms); in the collapsed rail into the library's
   icon, and on phones into the drawer at the foot of the page. On the way
   back they grow out of it.
5. **Draw-in.** Only a widget that was not on screen before has its charts
   uncovered and bars grown (300 ms), and only once it has landed: until
   then its charts are complete.

The longest path (last step's last widget, then its draw-in) ends about
860 ms after the layout changes.

## The home page and the hand-off

The hero of the home page at `/` (`docs/screenshots/hero-handoff-full-speed.gif`).

- **The mark assembles** on load: four cells slide into place, the Marigold
  one last (560 ms, once). The headline, command bar and suggested goals rise
  in after it, 55 ms apart.
- **The scene** is a miniature of the 20 widgets. `HeroScene` asks the layout
  planner for the full dashboard and for three sample goals and writes each
  widget's place in each layout onto its card as custom properties; one CSS
  animation (14 s, transform and opacity) steps the cards from layout to
  layout, a short ripple apart. Parked widgets shrink into the scene's dock.
  It pauses when it is off screen, when the tab is hidden, and with its pause
  button (a loop this long must be stoppable).
- **The hand-off.** Choosing a goal (or "Open the dashboard") loads `/app`,
  and the two documents share one cross-document view transition
  (`@view-transition`, where the browser supports it; elsewhere the page
  simply loads):
  - as the home page goes, each miniature that can be seen takes its
    widget's transition name (`scene_controller.js`), and the command bar
    takes `command`;
  - on arrival the dashboard's widgets and its command bar carry the same
    names, so each miniature flies and grows into its real widget, and the
    command bar glides up and shrinks into the top bar, while the rest of
    the page cross-fades (old page out in 180 ms, new in 320 ms);
  - each flight is 480 ms on the strong ease-in-out, together, with no
    stagger: it is one gesture, seen once per visit. The browser's own
    flight animates width and height, so the head script keeps only where
    it starts and ends and flies there with a translate and a scale;
  - widgets with no miniature on screen fade in with the page, and library
    entries do too (a snapshot is drawn unclipped and would show through
    the sidebar's scrolled list).
  Only `/` to `/app` gets it: back to the home page, and every other
  navigation, is plain (both checked in `spec/system/home_spec.rb`).
- **Still version.** In the reduced-motion and simplified profiles, and under
  `prefers-reduced-motion`, the scene rests on the flagship layout, nothing
  assembles or rises in, there is no pause button because nothing moves, and
  choosing a goal simply loads the dashboard: the hand-off is skipped
  (`skipTransition()` on both pages for the profiles; the stylesheet does
  not opt in at all under the system setting).

## Rules

- **Transform and opacity only.** The browser's default snapshot animation
  (which animates width and height) is switched off; a spec reads the
  keyframes of every choreographed animation and fails on any other property.
- **Nothing travels blank.** A widget that was already on screen keeps its
  charts and figures as they were for the whole flight.
- **Figures count only when their value changed**: when a widget's data has
  been reloaded for a goal's bank, merchant or time range and the number is
  different. Only the large KPI figures count, from the old value to the new
  one (300 ms). The changing digits are `aria-hidden`; the real value sits
  beside them, visually hidden, so a screen reader only ever reads the final
  value. The live-region announcement is unchanged.
- **No motion when it is not wanted.** In the reduced-motion and simplified
  profiles, and under `prefers-reduced-motion`, there is no travel, tilt,
  counting or draw-in: boxes jump and cross-fade in 120 ms.
- **Never while typing.** A morph starts only when a goal is submitted, and
  figures do not count while a text field with content has focus.
- **Clickable throughout.** Chrome sends every pointer event to the page root
  while a view transition runs, so the controller finds the control under the
  pointer itself, ends the remaining motion (the layout underneath is already
  final) and activates it. The stagger never makes anyone wait.
- **Interruptions end cleanly.** A new goal, or the return, arriving
  mid-morph first calls `settle()`: snapshot animations are cancelled,
  counting figures show their final value, markers are removed. Specs cover
  an interrupted morph and an interrupted return: the final layout equals
  the plan, no two widgets overlap and nothing is left running.
- **Cheap to start.** Only widgets on screen before or after are given a
  snapshot; one far below the fold at both ends simply is where it is.

## Measured frame rates

Measured by `script/morph_capture.rb` on 5 December 2026, after the visual
refresh: the time between animation frames from the trigger until everything
has settled, at a 1440 by 900 window, and again with Chrome's CPU throttle
at 4x (`Emulation.setCPUThrottlingRate`, the same control as the Performance
panel). A goal can start from two places, so both are measured: the
first-visit hero, whose scene hands over to the workspace, and the compact
top bar a returning visitor has. Each case was run 3 times; the table
gives the run with the median frame rate, and the range across the runs.
Raw figures are in `docs/screenshots/morph-frame-rates.json`.

| | Movement | Median | Range of 3 runs | Worst frame (median run) |
|---|---|---|---|---|
| Normal speed | Morph, from the first-visit hero | 50 fps | 48 to 52 | 117 ms |
| Normal speed | Return, from the first-visit hero | 48 fps | 40 to 50 | 167 ms |
| Normal speed | Morph, from the compact bar | 51 fps | 48 to 51 | 100 ms |
| Normal speed | Return, from the compact bar | 44 fps | 42 to 44 | 117 ms |
| CPU throttled 4x | Morph, from the first-visit hero | 38 fps | 33 to 39 | 367 ms |
| CPU throttled 4x | Return, from the first-visit hero | 35 fps | 34 to 35 | 367 ms |
| CPU throttled 4x | Morph, from the compact bar | 42 fps | 41 to 43 | 317 ms |
| CPU throttled 4x | Return, from the compact bar | 35 fps | 35 to 37 | 367 ms |

Before the refresh this document recorded, from single runs: morph 52 fps
and return 49 fps at normal speed; morph 41 fps and return 34 fps throttled.

What these do and do not say:

- The machine was headless Chrome inside WSL2 **without a GPU**, so every
  frame was composited in software. A browser with a GPU should do better;
  that has not been measured.
- The worst frame in every row is the single pause at the start, when the
  browser takes its pictures of the widgets. After it, frames are mostly
  17 to 33 ms.
- **At normal speed nothing changed**: 50 fps from the hero and 51 fps
  from the compact bar, against 52 before.
- **Throttled, the compact-bar morph is where it was** (42 fps against 41).
  **The first-visit morph is a little lower** (38 fps), because its first
  frame is longer: about 367 ms against 317 ms. Two experiments, one
  with the miniature flights turned off and one with the command bar's
  flight turned off, did not shorten that frame (34.5 and 36.2 fps against
  36.1 in the same session). The cost is in replacing a larger first
  screen, not in the hand-off's animation. A visitor meets it once.
- A second session the same day, five runs per case, gave: from the hero
  51 and 49 fps at normal speed and 39 and 34 fps throttled (morph and
  return); from the compact bar 53 and 51, and 40 and 34.
- Throttled figures move between sessions on this machine. The code from
  before the refresh, re-measured in the same session as three single runs,
  gave 34, 37.5 and 42 fps for the morph.

## Known limits

- Travel needs the View Transitions API. Without it the layout changes at
  once with no motion; everything still works.
- A widget that is off screen at one end is flown as a single picture (the
  browser only photographs what is on screen), so it does not cross-fade
  between its two sizes on the way; it is scaled instead.
- A widget far below the fold at both ends does not move at all.
