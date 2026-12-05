# The task timer ("Time a task").
#
#   GET  /timer_runs   this visitor's recorded runs and the averages per
#                      mode, as a Turbo Frame for the timer panel
#   POST /timer_runs   { mode:, clicks:, duration_ms:, bank:, method:, viewport: }
#
# Runs belong to the anonymous visitor and are stored apart from feedback.
# The POST changes stored data, so it keeps CSRF protection, validates its
# input and is rate limited.
class TimerRunsController < ApplicationController
  WRITES_PER_MINUTE = 30
  SHOWN = 50

  rate_limit to: WRITES_PER_MINUTE, within: 1.minute, store: Rails.cache, only: :create,
             by: -> { visitor_id },
             with: -> { render json: { errors: [ "too many requests, try again in a minute" ] }, status: :too_many_requests }

  rescue_from ActionDispatch::Http::Parameters::ParseError do
    render json: { errors: [ "request body must be valid JSON" ] }, status: :unprocessable_content
  end

  def index
    runs = current_visitor ? current_visitor.timer_runs.order(created_at: :desc).to_a : []
    render partial: "timer_runs/results", locals: { runs: runs.first(SHOWN), total: runs.size, summary: TimerRun.summary(runs) }
  end

  def create
    body = request.request_parameters
    errors = []
    errors << "clicks must be a whole number" unless body["clicks"].is_a?(Integer)
    errors << "duration_ms must be a whole number" unless body["duration_ms"].is_a?(Integer)
    errors << "bank must be a bank code" unless Bank.exists?(code: body["bank"].to_s)
    errors << "method must be one of: #{Transaction::PAYMENT_METHODS.join(', ')}" unless Transaction::PAYMENT_METHODS.include?(body["method"])
    return render(json: { errors: errors }, status: :unprocessable_content) if errors.any?

    run = current_visitor!.timer_runs.new(
      mode: body["mode"].to_s, clicks: body["clicks"], duration_ms: body["duration_ms"],
      answer_bank: body["bank"], answer_method: body["method"],
      viewport: body["viewport"].to_s.presence_in(%w[desktop tablet phone])
    )
    if run.save
      render json: { id: run.id, correct: run.correct, seconds: run.seconds.round(1), clicks: run.clicks }, status: :created
    else
      render json: { errors: run.errors.full_messages }, status: :unprocessable_content
    end
  end
end
