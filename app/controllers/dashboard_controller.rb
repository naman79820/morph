# The static dashboard: all 20 widgets in their default sizes.
# ?size=compact|standard|expanded forces one size variant on every widget,
# which is how the size variants are previewed and tested before the
# layout planner (Task 2) assigns sizes per widget.
class DashboardController < ApplicationController
  def show
    @seeded = Transaction.exists?
    return unless @seeded

    @context = DashboardContext.new
    @demo_day = @context.day
    @forced_size = params[:size].presence_in(Widgets::SIZE_NAMES.map(&:to_s))
    @widgets = Widgets.build(@context, size: @forced_size)
  end
end
