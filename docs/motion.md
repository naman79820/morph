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
3. **Widgets travel.** Each widget that is on screen before and after moves
   from its old box to its new one in 400 ms, lifting 70px towards the viewer
   with a small tilt and a deeper shadow at the top of the arc. Steps leave
   40 ms apart and widgets within a step 15 ms apart, capped at 160 ms, so
   they land in step order.
4. **Parked widgets fly into the dock**, shrinking into their own chip
   (340 ms). On the way back they grow out of it.
5. **Arrivals and departures point the way.** A widget that was below the
   fold rises in from below; one that is leaving the screen drifts towards
   where it went.
6. **Draw-in.** Only a widget that was not on screen before has its charts
   uncovered and bars grown (300 ms), starting as it starts to appear.

The longest path (last step's last widget, then its draw-in) ends about
860 ms after the layout changes.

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

Measured by `script/morph_capture.rb` on 5 December 2026: the time between
animation frames from the trigger until everything has settled, at a
1440 by 900 window, and again with Chrome's CPU throttle at 4x
(`Emulation.setCPUThrottlingRate`, the same control as the Performance
panel). Raw figures are in `docs/screenshots/morph-frame-rates.json`.

| | Average | Worst frame | Frames over 33 ms |
|---|---|---|---|
| Morph, desktop | 53 fps | 83 ms | 1 of 68 |
| Return, desktop | 49 fps | 100 ms | 2 of 41 |
| Morph, CPU throttled 4x | 40 fps | 333 ms | 6 of 65 |
| Return, CPU throttled 4x | 13 fps | 417 ms | 8 of 17 |

What these do and do not say:

- The machine was headless Chrome inside WSL2 **without a GPU**, so every
  frame was composited in software. A browser with a GPU should do better;
  that has not been measured.
- The worst frame in every row is the single pause at the start, when the
  browser takes its pictures of the widgets. After it, frames are mostly
  17 to 33 ms.
- The throttled return is the weak spot: it re-shows all 20 widgets at
  once, and under a 4x throttle without a GPU that start-up pause and the
  frames after it are long. It is one run, not an average of several.

## Known limits

- Travel needs the View Transitions API. Without it the layout changes at
  once with no motion; everything still works.
- At 1440 by 900 the flagship goal's first widget comes from below the
  fold, so the first screen of that morph shows one widget rising in and
  ten flying to the dock rather than many widgets crossing the grid. Goals
  whose widgets start on screen (the settlement report, for example) show
  more travel.
