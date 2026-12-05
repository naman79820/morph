# The intent engine

Turns a typed goal ("why are UPI payments failing at Kaveri Bank") into an
IntentSpec the layout planner can score against. Two tiers behind one call,
`IntentEngine.resolve(text)`:

```
typed goal -> rules tier ------- confident (>= 0.6) -----------------> IntentSpec  "Rules"
                 |
                 '- not sure --> language model (if a key is set) --> IntentSpec  "Language model (Groq)"
                                      |
                                      '- no key, timeout, error, bad output, rate limit
                                           -> the rules' best guess                 "Rules, low confidence"
                                           -> or, if rules found nothing: no intent, a helpful message
```

The screen always says which tier answered. An error is never shown.

Code: `app/intent/`. Try it: `bin/rails "intent:explain[why is kaveri upi failing]"`.

## Rules tier (`RulesClassifier`)

Plain Ruby, pure: the text and a catalogue of known names in, an IntentSpec
and a confidence out. No network, no database.

**Words.** The goal is lowercased and split into words. Two words match if
their stems match ("failing" = "failed") or, when both have five letters or
more, they are one typo apart ("faild" = "failed").

**Task type: a keyword vote.** Strong cues count 2, weak cues count 1.

| Task type | Strong cues | Weak cues |
|---|---|---|
| investigate | investigate, why, root cause, what happened, outage | failed, failures, errors, timeouts, spike, down |
| report | report, summary, reconcile, statement | settlement, payout, export |
| resolve | refund, fix, resolve, sort out, reverse | release, clear, retry |
| compare | compare, versus, vs, difference between | against |
| monitor | monitor, watch, keep an eye on, overview | status, health |

The highest total wins; a tie goes to the earlier row. Naming two banks or two
merchants adds one vote for compare. With no cue at all but a recognised name,
the task defaults to monitor.

**Entities: looked up, never invented.** The catalogue (`EntityCatalog`) lists
every bank, merchant, payment method and failure reason with the phrases
people use for it. Longest phrases are tried first, exact matches before
typo-tolerant ones, and a word belongs to one entity only. Payment references
are found by their pattern. A name that is not in the catalogue ("Atlantis
Bank") is reported back to the user and left out.

**Time range.** "yesterday", "last hour", "this week" and "last 7 days" map to
presets; anything else is today. **Urgency** is high if the goal says urgent,
asap, immediately, critical, outage or emergency.

**Confidence: how sure of the task, plus what was recognised, minus doubts.**

| Part | Value |
|---|---|
| Task from a strong cue | 0.6 |
| Task from weak cues only | 0.4 |
| No cue, only a name | 0.2 |
| At least one entity recognised | +0.2 |
| An explicit time phrase | +0.1 |
| A second task type also got votes and is level or one point behind | -0.2 |
| A typo was corrected | -0.1 |
| A name was not recognised | -0.1 |

Capped at 0.95: rules never claim certainty.

### Measured accuracy

`spec/fixtures/goal_phrasings.yml` holds 47 goals as people might type them,
labelled by hand before the classifier was run on them, including typos,
names that do not exist and goals the rules were expected to miss. Measured
with `bin/rails intent:accuracy` (also printed by the spec suite):

- **41 of 47** phrasings fully correct (task type and every entity).
- The rules answered 35 confidently (0.6 or above); 34 of those were correct.
- Five of the six misses scored below 0.6, so they would be handed to the
  model. The sixth is a confident mistake: "Voltline settlement was short,
  check it" is read as a report, because "settlement" is its only cue.

The fixture is a measuring stick: do not edit its labels to raise the number.

## Language-model tier (`LlmClassifier`, `LlmAdapters::Groq`)

Used only when the rules score below 0.6 and `GROQ_API_KEY` is set.

- **Provider and model:** Groq, `openai/gpt-oss-20b`, asked for structured
  output that must match a strict JSON schema. 4 second timeout.
- **What the model receives:** the goal and the list of valid codes.
- **What is done with its answer:** it is only ever used as IntentSpec fields.
  It is validated by `IntentSpec.from_h`; any entity code not in the catalogue
  is dropped; a payment reference is kept only if it was typed in the goal.
  The model never sees or produces layout.
- **Caching:** answers are remembered for an hour by normalised goal text.
- **Rate limit:** 10 model calls a minute per visitor (an anonymous signed
  cookie); beyond that the rules' best guess is used.
- **The key** is read from the environment (`.env`, git-ignored; see
  `.env.example`) and never committed. Specs stub HTTP, so tests never call out.

The cache and the rate-limit counters live in `Rails.cache`, which in
production is the database-backed Solid Cache, shared by every server
process.

## Inferred intent

A goal can also come from an alert (`AlertIntent`) or from the visitor's
recent activity (`SuggestionDetector`). Both give an IntentSpec with source
`inferred`, shown as "Inferred from an alert" or "Inferred from your recent
activity". See `docs/accessibility.md` for the rules and for how the page
avoids surprising the user.

## In the browser

The command bar (Ctrl+K or Cmd+K, or click it) posts the text to `POST /morph`.
The answer's `engine` key carries the tier, label, confidence and message, and
the page shows them as they are. What was understood appears as editable
tokens (task, time, bank, merchant, method, reason); changing one posts the
edited intent back and re-plans, labelled "Edited by you". Recent goals
(kept in the browser's local storage) appear in the suggestion list.

### Suggestions while typing

As a goal is typed the command bar shows a list (an ARIA combobox with a
listbox; `app/javascript/controllers/suggest_controller.js`):

1. **Run as typed**, with what the rules tier understands right now shown as
   tokens. This comes from `GET /understand?q=...` (`SuggestionsController`),
   which calls `RulesClassifier` directly. It never builds the `IntentEngine`,
   so **the language model cannot be called while someone is typing**; a spec
   sets a key and checks that no request leaves. The model may still be used
   after the goal is submitted, exactly as before.
2. **Names** that complete the word being typed: banks, merchants, payment
   methods and failure reasons from the catalogue already in the page, with
   one wrong, missing or extra letter forgiven after three letters, and
   payment references (looked up by prefix on the server).
3. **Goals** that contain every word typed: recent goals first, then the
   suggested ones, with the matching part marked.
4. If nothing matches and nothing is understood, it says so and offers the
   suggested goals.

Goal and name matching runs in the browser on every keystroke, so those
rows never wait for the network. The "understood" row is asked for 30 ms
after the last keystroke; locally the answer is back within about 50 ms of
the key, and on a hosted copy it takes one round trip. The list is an
overlay, so opening it moves nothing. Arrow keys move through it, Enter runs
the chosen goal or the typed text, Tab completes a name, Escape closes it.
