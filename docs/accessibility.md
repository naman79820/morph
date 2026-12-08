# Accessibility profiles, the phone flow and inferred intent

## The principle

**A profile removes content only when fewer, larger things help that user.**
Low vision and simplified get a different plan. Keyboard-only and reduced
motion keep exactly the default plan, because seeing less does not help
someone who navigates by keyboard or dislikes motion; they differ in the
interface instead.

Operating-system preferences are honoured directly and do not choose a
profile: `prefers-reduced-motion` removes travel in every profile, and
`prefers-contrast: more` applies the stronger text and borders in every
profile. A visitor starts in the default profile until they pick one in the
sidebar; the choice is stored against their anonymous visitor.

## What each profile changes

In the layout planner (`LayoutPlanner::PROFILE_RULES`):

| | Default | Low vision | Keyboard-only | Reduced motion | Simplified |
|---|---|---|---|---|---|
| Widget budget (desktop / tablet / phone) | 10 / 8 / 6 | 6 / 5 / 4 | 10 / 8 / 6 | 10 / 8 / 6 | 5 / 4 / 3 |
| Smallest size | compact | standard | compact | compact | standard |
| Density | comfortable | spacious | comfortable | comfortable | spacious |
| Steps | the task's flow, then others | same | same | same | the task's flow only, without the context step, answer first: Root cause before Failed transactions |
| One step at a time | phone only | every viewport | phone only | phone only | every viewport |
| Motion the plan asks for | move | move | move | none | none |

In the interface (`data-profile` on `<html>`, rules at the end of the stylesheet):

| | Default | Low vision | Keyboard-only | Reduced motion | Simplified |
|---|---|---|---|---|---|
| Text size | 100% | 125% | 100% | 100% | 112.5% |
| Minimum target size | 24px | 44px | 32px | 24px | 44px |
| Contrast | normal | stronger text and borders | normal | normal | normal |
| Focus ring | 2px | 3px | 3px | 2px | 3px |
| Motion (`docs/motion.md`) | full choreography | full choreography | full choreography | no travel, tilt, counting or draw-in: 120 ms fade | no travel, tilt, counting or draw-in: 120 ms fade |
| An alert | morphs after a pause | after a pause | after a pause | asks first | asks first |

All sizes are in rem, so a larger root text size scales the whole interface,
grid rows included. Focus order follows the plan in every profile, because
widgets are put in the document in the plan's step order.

## The phone flow

The plan itself says how a goal is presented: `flow` is `stepped` or `scroll`.
The browser only obeys.

- In a stepped plan one step is on screen at a time: its heading, then its
  widgets, lead widget first. Each step's grid rows are numbered from 1.
- The bar is one compact row: the goal (tap it to open the command bar,
  the understood tokens and the step list), "2 of 4" with a thin progress
  line, and Previous and Next buttons. Screen readers hear "Step 2 of 4".
- Changing step moves focus to the new step's heading and returns to the top.
- The step navigation still jumps straight to any step.
- Ctrl+. and Ctrl+, go to the next and previous step on every viewport (in a
  scrolling plan they scroll to the step's heading).

## Inferred intent

Two things can suggest a goal nobody typed. Both produce an IntentSpec with
source `inferred`, and neither surprises the user.

**An alert** (`AlertIntent`, pure Ruby). The alert's fields become the intent:

| Alert field | Becomes |
|---|---|
| Metric about refunds / settlements / anything else | task type resolve / report / investigate |
| Bank, merchant, payment method | the matching entities |
| Severity critical / warning / info | urgency high / normal / low |

Confidence says how specific the alert is: 0.5, plus 0.2 if it names a bank or
merchant, plus 0.1 for a payment method, plus 0.1 if critical, at most 0.9.
The seeded Kaveri Bank alert scores 0.9.

The "Simulate alert" button, labelled as a simulation, replays that seeded
alert; nothing is stored. The alert is announced at once in a banner. The
layout changes only after 3 seconds without typing, clicking or scrolling, so
it never moves under the user's hands; "Switch now" and "Not now" are offered
meanwhile. After the change a prominent Undo returns to exactly the layout
that was there. In the simplified and reduced-motion profiles nothing changes
until the user says so.

**Recent activity** (`SuggestionDetector`, pure Ruby). The rule: in the last
10 minutes the visitor showed interest in at least 3 different widgets
(pinning, restoring from the widget library, or reading for 10 seconds or more) whose
strongest task type is the same one, and that is not the task of the
workspace they are in. The page then offers a switch ("It looks like you are
investigating a problem. Switch to a layout for that?"). It never switches by
itself, and a declined suggestion is not offered again on that page.

## Announcements, focus and keyboard

- Every morph is announced through a polite live region: "Layout changed. 4
  steps, 10 widgets. Step 1: Failed transactions."
- After a goal runs, focus lands on the first step's heading. After pinning,
  dismissing or restoring, focus follows the widget (to its pin button, its
  widget library entry, or the widget itself). After returning to the dashboard it lands
  in the command bar.
- A skip link is the first tab stop. Every control is a real link, button,
  select or input. Scrollable tables and feeds are tab stops so they can be
  scrolled from the keyboard.
- Shortcuts: Ctrl+K command bar, Ctrl+I inspector, Ctrl+. / Ctrl+, next and
  previous step, Escape to close the inspector or leave the goal.

## What was tested, and what was not

Automated, in the spec suite:

- **axe-core** (4.14, through `axe-core-rspec`) on four pages: the home
  page, the dashboard, the flagship workspace, and the workspace with the
  inspector open; in each of the five profiles and both themes (40 checks).
  Also a simulated control in its finished state, in both themes, and the
  home page at 1440 and 390 pixels in both themes (`home_spec.rb`). They
  report no violations. Two kinds of problem were found and fixed on the way: scrollable
  regions without keyboard access, and a skipped heading level.
- **Keyboard only:** the flagship flow from typing the goal to stepping,
  pinning, dismissing, restoring, opening the inspector and returning, using
  only key presses; every control reachable by Tab with focus never stuck;
  a visible focus ring on focused controls.
- **Behaviour:** the alert morph waits while the user types; the ask-first
  profiles do not change by themselves; the phone flow shows one step and
  moves focus to its heading; each profile's plan against the table above.

Not tested:

- No testing with a screen reader, screen magnifier, switch device or voice
  control.
- No testing with people who use assistive technology.
- axe-core detects only a portion of accessibility problems; passing it does
  not show the app is accessible.
- Reduced motion is checked by its rules and state, not by observing the
  animation.

This project makes **no claim of conformance** to WCAG or any other standard.

## The shell and the home page

- The sidebar is a landmark with its own label; its icon rail keeps every
  control's name as real text, shown as a tooltip beside the icon on hover
  and on keyboard focus, so nothing is identified by an icon alone.
- On small screens the sidebar is a drawer: the menu button says whether it
  is open, focus moves into it, Escape closes it and returns focus to the
  button, and it is out of the tab order while closed.
- The home page's moving scene, its typed goal and its tokens are
  decorative and hidden from assistive technology; the line beside it says
  the same thing in words, and the typing is never the field's value. It
  has a pause button, holds still on hover and while anything in the hero
  has focus, pauses off screen and in a hidden tab, and stops once the
  visitor types. In the reduced-motion and simplified profiles and under
  `prefers-reduced-motion` it is a still picture, nothing below it rises in,
  tilts or counts, and the hand-off into the dashboard is skipped too. The
  before-and-after slider is a native range input with a spoken value, with
  a button at each end; the profile buttons are toggle buttons whose note
  is a polite status message. The home page has its own skip link, one `h1`, headed sections and
  the same command bar (combobox) as the dashboard; axe runs on it in both
  themes at 1440 and 390 pixels.
- Status is never colour alone: every pill carries its word.
- The sidebar's width is fixed in pixels, so the low-vision profile's larger
  text does not squeeze the grid into a narrower layout.
