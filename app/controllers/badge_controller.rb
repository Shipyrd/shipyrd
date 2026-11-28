# frozen_string_literal: true

class BadgeController < ApplicationController
  skip_before_action :authenticate, only: %i[deploy lock]
  before_action :load_destination

  def deploy
    respond_to do |format|
      format.json
    end
  end

  def lock
    respond_to do |format|
      format.json
    end
  end

  private

  def load_destination
    application = Application.find_by!(badge_key: params.expect(:application_id))
    @destination = application.destinations.find_by!(
      name: params.expect(:id) == "default" ? nil : params.expect(:id)
    )
  end
end
