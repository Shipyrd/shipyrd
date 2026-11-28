class Api::MeController < Api::BaseController
  before_action :require_active_subscription

  def show
    @user = current_user
    @organizations = current_user.organizations.order(:name)
  end

  private

  def require_active_subscription
    return if community_edition?
    return if current_user.organizations.any?(&:active_subscription?)

    render_subscription_required
  end
end
