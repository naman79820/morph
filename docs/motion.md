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

Every moving part of the home page shows a step of how Morph works. All of
it is CSS on HTML the server rendered (no images, video or animation
library), all of it is transform and opacity, and none of it plays when
motion is not wanted (see "Still version" below).

- **The mark assembles** on load: four cells slide into place, the Marigold
  one last (560 ms, once).
- **The headline rises in word by word** (520 ms each, the gaps between
  words shrinking, `HomeHelper#rising_words`), the line under it faster
  (420 ms), then the command bar (from 640 ms) and the suggested goals.
  Every word holds its place from the start, so nothing reflows.
- **The demonstration** (`scene_controller.js`) loops through four sample
  goals:
  1. the goal is "typed" into the command bar: a picture laid over the
     empty field (never its value), each character fading in at its moment
     (`HomeHelper#typed_chars`, 30 to 75 ms apart). On a phone a goal wider
     than the field slides left as it is typed, as a real field scrolls;
  2. the rules tier's tokens for that goal (`GoalReading`, the same reading
     the suggestion list shows) rise in under the bar (340 ms each on the
     strong ease-out, 70 ms apart), into a row whose height is reserved for
     the longest set. Every token keeps one height whatever the set: a
     goal with two tokens must not stretch them to fill the room kept for
     a goal with five, which is what made the row jump from goal to goal;
  3. the miniature (each card showing its widget's real title and a small
     excerpt of what it shows today, `MiniPreview`: the figure, the line,
     the first rows; parked cards keep only their title) moves into the
     layout the planner gives that goal: each
     card carries its place in every layout as custom properties, the
     stage's `data-frame` picks one, and the change is a CSS transition
     (720 ms, strong ease-in-out), each card waiting 28 ms per row further
     down it lands, so it settles in reading order. A card is stretched
     unevenly between layouts, so its content is laid out at the card's
     real size and counter-scaled on the same transition: text is never
     squashed at rest, and nothing but transform moves. A
     one-step-at-a-time layout shows only its first step, as the real page
     first does;
  4. it holds 2.8 s, the goal and tokens fade, and the next goal is typed;
     after the last, back to the dashboard.
  It holds still while the pointer is over the field or the scene, while
  anything in the hero has focus, with its pause button, off screen and in
  a hidden tab, and stops for good once the visitor types: nothing animates
  while someone is typing.
- **How it works**: each of the four cards plays its step once as it scrolls
  into view: dots run along three signal lines into "One goal"; a goal's
  tokens rise in under it; six widgets' scores fill as bars in registry
  order, then the rows sort by score; the miniature rearranges from the
  dashboard into the workspace. The final state is the default, and the
  start state applies only before the card has been seen.
- **Before and after**: the miniature from the dashboard to the flagship
  workspace, driven by the visitor: a slider (the cards follow it directly,
  interpolated with `--t`) or the two ends (a full transition).
- **One goal, five ways of working**: the flagship workspace re-planned for
  each accessibility profile as its button is pressed. Profiles whose plan
  asks for no motion (reduced motion, simplified) are reached the way the
  real page reaches them, with a quick cross-fade instead of travel. The
  note under it says what changed, in a box sized for the longest note.
- **Numbers** roll once into place as they scroll into view: each digit is a
  column of 0 to 9 that slides to its value (transform only, fixed-width
  digits). The real number sits beside it for screen readers.
- **Depth**: headings, ledes and cards rise 14 px and fade in once as they
  scroll into view (520 ms, cards in a row 70, 50 and 30 ms apart); cards
  tilt up to 2.5° toward a mouse (fine pointers with hover only); buttons
  press in like every button; "Open the dashboard" leans its caret 2 px on
  hover. The scroll reveal is armed by the head script before the first
  frame, only on `/` and only when motion is wanted, so nothing is drawn and
  then hidden.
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
  `prefers-reduced-motion`, the scene rests on the flagship layout with that
  goal's tokens shown, nothing assembles, rises, types, tilts, reveals or
  counts (every figure is drawn in its final state), there is no pause
  button because nothing moves, the visitor's own choices in the two
  interactive miniatures cross-fade, and choosing a goal simply loads the
  dashboard: the hand-off is skipped (`skipTransition()` on both pages for
  the profiles; the stylesheet does not opt in at all under the system
  setting).

## Small motions on the dashboard

Only where a change would otherwise be missed, each 140 to 220 ms, transform
and opacity, and none in the profiles without motion or under
`prefers-reduced-motion`:

- **the widget library's count** rises into place when it changes (a widget
  parked or brought back), so the change is seen where the eye is not;
- **a notice arriving in the bar** (a simulated alert, or a suggestion) drops
  in 6 px, readable from its first frame;
- **the step that becomes current** settles its number (`scale(0.8)` to 1);
- **a library entry's reason** grows a little out of its entry as it opens,
  and lingers 160 ms as it closes instead of vanishing.

A third pass (8 December) went through the whole site for anything that
still appeared or vanished with no bridge, and kept only what is seen now
and then:

- **a panel** ("About", "Time a task") settles in from 8 px below with its
  backdrop (opacity 180 ms, transform 220 ms, strong ease-out) and closes at
  once: leaving is never waited for;
- **"Why this layout" as a drawer** (windows too narrow to dock it) slides in
  from the edge it lives on (260 ms, the drawer curve), as the docked panel
  already did;
- **the widget library's groups and the accessibility menu** unfold in the
  open sidebar (height, 200 ms), so what is below moves with them instead of
  jumping. This is the one place a box's size is animated, because the
  size is the change; browsers that cannot animate a `details` element's
  content open it at once. From the rail the menu is a flyout and grows out
  of its button (180 ms);
- on the home page, **the pause button's two icons** give way to each other
  (140 ms), **the note under the profile miniature** settles in when the
  profile changes (220 ms), **the suggested goals** lift 1 px under a mouse,
  and the header's links take their hover colour over 140 ms.

These are declared only when the system has not asked for reduced motion,
and the reduced-motion and simplified profiles switch them off. A spec
opens a panel, the accessibility menu and a library group with every
animation slowed to a tenth, and fails if anything is caught moving in
either profile or under the system preference.

Looked at and left alone, on purpose: the command bar and its suggestion
list (used from the keyboard many times a day: they stay instant), the
theme switch (every colour changes in one frame, so nothing fades out of
step), charts and tables (data being read does not move for style), and the
pin button (pinning re-plans the layout, and the widget's own flight is the
feedback).

## Simulated controls

The Resolution actions widget offers the controls the plan chose for the
goal (`ControlPlanner`). Running one is feedback, seen a few times a visit,
so it is small and quick (`controls_controller.js`):

- the button presses in (`scale(0.97)`, 100 ms), like every button;
- while it "works" (700 ms, a stand-in for a real request, not an
  animation) an arc turns beside the word Running (linear, 800 ms a turn);
- when done, a tick settles in (opacity and `scale(0.85)` to 1, 180 ms on
  the strong ease-out) and the line "Simulated: nothing was sent and no
  data changed." fades in (180 ms). A screen reader hears the same line.
- the button keeps one width for Run, Running and Done, so nothing in the
  row moves when the word changes;
- a change of goal reorders the list at once, inside the morph: the widget's
  own flight is the movement, so the rows do not animate on their own.

In the reduced-motion and simplified profiles, and under
`prefers-reduced-motion`, the words change and nothing turns, settles or
fades (`spec/system/controls_spec.rb`).

## Rules

- **Transform and opacity only.** The browser's default snapshot animation
  (which animates width and height) is switched off; a spec reads the
  keyframes of every choreographed animation and fails on any other property.
  The one exception is the two folding boxes in the sidebar (see "Small
  motions"), which animate their height because the height is the change.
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

Measured by `script/morph_capture.rb` on 8 December 2026, after the home
page moved to `/` and the dashboard to `/app`, at a 1440 by 900 window, and
again with Chrome's CPU throttle at 4x (`Emulation.setCPUThrottlingRate`,
the same control as the Performance panel). Two kinds of movement:

- **the morph and the return on the dashboard**, from the top bar: the time
  between animation frames from the trigger until everything has settled;
- **the hand-off from the home page**: on the arriving dashboard, from its
  first frame until the view transition has finished and everything has
  settled. This includes the new page's own first frames, so it is a
  harder measure than the morph's.

Each case was run 3 times; the table gives the run with the median frame
rate, and the range across the runs. Raw figures are in
`docs/screenshots/morph-frame-rates.json`.

| | Movement | Median | Range of 3 runs | Worst frame (median run) | Frames over 33 ms |
|---|---|---|---|---|---|
| Normal speed | Morph, from the top bar | 48 fps | 46 to 49 | 83 ms | 3 |
| Normal speed | Return, from the top bar | 48 fps | 47 to 49 | 50 ms | 4 |
| Normal speed | Hand-off, home page to dashboard | 31 fps | 29 to 33 | 67 ms | 6 |
| CPU throttled 4x | Morph, from the top bar | 37 fps | 37 to 39 | 233 ms | 5 |
| CPU throttled 4x | Return, from the top bar | 40 fps | 37 to 40 | 217 ms | 3 |
| CPU throttled 4x | Hand-off, home page to dashboard | 12 fps | 12 to 15 | 333 ms | 4 |

These are from the evening of 8 December, after the KPI cards and the
sidebar were reworked (one line per row in the cards, icon buttons for pin
and dismiss, a compact library with folding groups). A first run minutes
earlier gave 48, 48 and 33 fps at normal speed and 37, 39 and 13 throttled.
A third run later that evening, made when the GIFs were re-recorded after
the home page's pills and the third motion pass, gave 50, 48 and 31 fps at
normal speed and 38, 38 and 13 throttled (the table and the JSON file keep
the second run).

**The throttled hand-off is slower than before this rework** (12 to 15 fps,
against 18 to 24 earlier the same day). The frame gaps (`GAPS=1`) show where:
the arriving page's first two frames take 250 to 370 ms each while it is
laid out, and the flight after them runs at 17 to 33 ms a frame, as before.
At normal speed the hand-off is where it was. The cause inside the first
layout has not been isolated.

Before the rework, after the home page's motion pass (the hero's miniature
now moves by frames, and the dashboard gained the small motions listed
above), the same method gave 50, 49 and 33 fps at normal speed and 40, 40
and 23 throttled. Earlier that day, after the library's scroll box became the
steady part of the sidebar, the same method gave 50, 47 and 32 fps at normal
speed and 41, 41 and 25 throttled. Two other runs that day gave 46 to 47 fps
for the morph and the return and 31 to 32 for the hand-off at normal speed,
and 37 to 38 and 22 to 25 throttled: that spread is this machine's
variation, and it is largest for the throttled hand-off.

On 5 December, with the hero still at the top of the dashboard, this
document recorded (same method): from the compact bar, morph 51 fps and
return 44 fps at normal speed, 42 and 35 fps throttled; from the
first-visit hero, morph 50 fps and return 48 fps, 38 and 35 fps throttled.

What these do and do not say:

- The machine was headless Chrome inside WSL2 **without a GPU**, so every
  frame was composited in software. A browser with a GPU should do better;
  that has not been measured.
- **The morph and the return are where they were**: 48 fps each at normal
  speed against 44 to 51 before, and 37 and 40 fps throttled against 35 to 42. The
  differences are within what this machine varies between sessions. The
  worst frame is still the pause at the start, when the browser takes its
  pictures of the widgets.
- **The hand-off is slower: about 31 fps at normal speed, 12 to 15 throttled
  (see above).** At normal speed its
  frames during the flight are mostly 33 to 50 ms (the frame gaps are
  printed by `GAPS=1`). It flies about 20 snapshots at once, each scaled,
  over a cross-fade of the whole page, all composited in software here, and
  the arriving page lays itself out in the same window. One experiment,
  turning off the browser's plus-lighter blending of each snapshot pair,
  made no measurable difference (31 to 34 fps), so it was not kept. A
  visitor meets the hand-off once per visit, and in the reduced-motion and
  simplified profiles never.
- Throttled figures move between sessions on this machine.

### The home page

Measured by `script/home_frame_rates.rb` on 8 December 2026, same machine,
window and method (3 runs each, median run; raw figures in
`docs/screenshots/home-frame-rates.json`): 10 seconds of the hero's
demonstration, and a scroll gesture from the top of the page to the bottom
(`Input.synthesizeScrollGesture`, 1,600 px/s) through every reveal, figure
and count.

| | Movement | Median | Worst frame | Frames over 33 ms |
|---|---|---|---|---|
| Normal speed | Hero demonstration | 60 fps | 17 ms | 0 |
| Normal speed | Scrolling the page | 60 fps (59.7) | 33 ms | 0 |
| CPU throttled 4x | Hero demonstration | 60 fps (59.9) | 33 ms | 0 |
| CPU throttled 4x | Scrolling the page | 59 fps (58.6) | 33 ms | 2 |

Both run at the display's rate, above the dashboard's morph: the cards move
by CSS transitions of transform and opacity, which the compositor runs, and
the page does no layout work per frame (10 layouts in the 10 seconds of the
demonstration, one per change of goal or token row).

## Known limits

- Travel needs the View Transitions API. Without it the layout changes at
  once with no motion; everything still works.
- A widget that is off screen at one end is flown as a single picture (the
  browser only photographs what is on screen), so it does not cross-fade
  between its two sizes on the way; it is scaled instead.
- A widget far below the fold at both ends does not move at all.
