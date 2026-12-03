# How feedback changes a widget's learned weight. Pure arithmetic, no
# database: FeedbackRecorder applies these to stored rows.
#
#   pin, or restore from the dock   +0.15   (and the widget is always placed)
#   dismiss                         -0.15   (and the widget is always parked)
#   looked at for 10 s or more      +0.05   once per widget per goal run,
#                                           and never more than +0.2 in total
#
# A weight starts at 1.0 and is clamped to 0.5..1.5 after every change.
module FeedbackRules
  WEIGHT_RANGE = (0.5..1.5)
  PIN_STEP = 0.15
  DISMISS_STEP = -0.15
  DWELL_STEP = 0.05
  DWELL_CAP = 0.2          # the most dwell alone can ever add
  DWELL_MIN_SECONDS = 10   # shorter looks teach nothing
  DWELL_MAX_SECONDS = 60   # the browser stops counting here

  module_function

  def clamp(weight) = weight.to_f.clamp(WEIGHT_RANGE).round(2)

  def after_pin(weight) = clamp(weight + PIN_STEP)

  def after_dismiss(weight) = clamp(weight + DISMISS_STEP)

  # Returns [new weight, new dwell bonus]. Nothing changes for a short
  # look, or once dwell has already added its full allowance.
  def after_dwell(weight, dwell_bonus, seconds)
    room = (DWELL_CAP - dwell_bonus.to_f).round(2)
    return [ clamp(weight), dwell_bonus.to_f ] if seconds < DWELL_MIN_SECONDS || room <= 0

    step = [ DWELL_STEP, room ].min
    raised = clamp(weight + step)
    # Count only what was really added, in case the weight hit its ceiling.
    [ raised, (dwell_bonus.to_f + (raised - clamp(weight))).round(2) ]
  end
end
