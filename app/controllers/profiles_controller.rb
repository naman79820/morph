# PATCH /profile: stores the accessibility profile the visitor chose.
class ProfilesController < ApplicationController
  rate_limit to: 60, within: 1.minute, store: Rails.cache, by: -> { visitor_id },
             with: -> { render json: { errors: [ "too many requests, try again in a minute" ] }, status: :too_many_requests }

  def update
    profile = request.request_parameters["profile"].to_s
    unless LayoutPlanner::PROFILES.map(&:to_s).include?(profile)
      return render json: { errors: [ "profile must be one of: #{LayoutPlanner::PROFILES.join(', ')}" ] }, status: :unprocessable_content
    end

    current_visitor!.update!(profile: profile)
    head :no_content
  end
end
