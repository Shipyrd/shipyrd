class ApiTokensController < ApplicationController
  before_action :require_session

  def update
    respond_to do |format|
      format.html do
        current_user.regenerate_token

        redirect_to edit_user_url(current_user), notice: "API token rotated. Anything using the old token will stop working."
      end
    end
  end

  private

  def require_session
    head :forbidden if @current_api_user
  end
end
