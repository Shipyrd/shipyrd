class ApplicationController < ActionController::Base
  rate_limit to: 60, within: 1.minute, by: -> { rate_limit_key }

  before_action :set_current_request_ip
  before_action :authenticate
  before_action :check_email_verification
  skip_forgery_protection if: -> { request.authorization.present? }
  rescue_from ActiveRecord::RecordNotFound, with: :handle_not_found

  helper_method :current_user, :current_organization, :require_admin, :current_admin?, :community_edition?,
    :email_requires_verification?

  def current_user
    return @current_api_user if @current_api_user

    return nil if session[:user_id].blank?

    if defined?(@current_user)
      @current_user
    else
      @current_user = User.find_by(id: session[:user_id])
    end
  end

  def current_admin?
    return false if current_user.blank?

    current_organization.admin?(current_user)
  end

  def current_organization
    return nil unless current_user

    @current_organization ||= requested_organization || session_organization
  end

  def requested_organization
    return nil if @current_api_user.blank?
    return nil if params[:organization_id].blank?

    current_user.organizations.find(params.expect(:organization_id))
  end

  def session_organization
    if current_user.organizations.count == 1 || session[:organization_id].nil?
      current_user.organizations.first
    else
      current_user.organizations.find_by(id: session[:organization_id])
    end
  end

  def require_admin
    redirect_to root_path unless current_admin?
  end

  def community_edition?
    ENV["COMMUNITY_EDITION"] != "0"
  end

  def email_requires_verification?
    current_user && current_organization&.applications_count&.positive? && !community_edition? && !current_user.email_verified?
  end

  private

  def set_current_request_ip
    Current.request_ip = request.remote_ip
  end

  def check_email_verification
    return unless email_requires_verification?
    return if json_request?
    return if current_user.verification_grace_period?

    redirect_to new_email_verification_path
  end

  def authenticate
    if request.authorization.present?
      case token_holder
      when Application then @application = token_holder
      when User then @current_api_user = token_holder
      else render json: {error: "Invalid token"}, status: :unauthorized
      end
    elsif current_user.blank?
      if request.format.json?
        render json: {error: "Authorization token required"}, status: :unauthorized
      else
        redirect_to main_app.new_session_url
      end
    end
  end

  # Who a request counts against for rate limiting. A valid token counts against
  # its holder: the hosted MCP server sends every one of its users from the same
  # address, and keyed by address they would all share one allowance. Anything
  # else, an invalid token included, counts against the address, so inventing
  # tokens cannot buy fresh allowances.
  def rate_limit_key
    holder = token_holder
    holder ? "#{holder.model_name.singular}/#{holder.id}" : request.remote_ip
  end

  # The Application or User the bearer token belongs to, or nil. Deploys take an
  # application token; everything else a user token. Memoized because the rate
  # limiter asks before #authenticate does, and one lookup serves both.
  def token_holder
    return @token_holder if defined?(@token_holder)

    token = authenticate_with_http_token { |bearer, _options| bearer }
    holder_class = controller_name == "deploys" ? Application : User

    @token_holder = token.presence && holder_class.find_by(token: token)
  end

  def handle_not_found(exception)
    respond_to do |format|
      format.html { raise exception }
      format.json { render json: {error: "Not found"}, status: :not_found }
    end
  end

  def json_request?
    request.format.json?
  end

  def organization_choices(organizations)
    organizations.map { |organization| {id: organization.id, name: organization.name} }
  end

  def render_validation_errors(record, **details)
    render json: {error: record.errors.full_messages.to_sentence, errors: record.errors, **details}, status: :unprocessable_content
  end
end
