# Locks and unlocks a destination for the hosted MCP server, as the token's user.
#
# Unlike DestinationsController#lock and #unlock, which serve the dashboard, this
# refuses to touch someone else's lock: it answers 409 and names the holder.
# Taking over a teammate's lock stays a deliberate act in the dashboard. Both
# actions are idempotent for the caller's own lock, and neither re-notifies when
# nothing changed.
#
# Errors carry a machine-readable `code` alongside `error`, so a client can tell
# "someone else holds it" from "no such destination" without parsing English.
class Api::LocksController < Api::BaseController
  before_action :set_application
  before_action :require_active_subscription
  before_action :set_destination

  # PUT /api/applications/:application_slug/destinations/:destination_name/lock
  def create
    change_lock { @destination.lock!(current_user) unless @destination.locked? }
  end

  # DELETE /api/applications/:application_slug/destinations/:destination_name/lock
  def destroy
    change_lock { @destination.unlock!(current_user) if @destination.locked? }
  end

  private

  # A slug is unique within an organization, not across them, so a user in two
  # organizations can have two applications with the same slug. organization_id
  # picks one; without it, an ambiguous slug is refused rather than guessed.
  def set_application
    scope = Application.where(organization: current_user.organizations)
    scope = scope.where(organization_id: params[:organization_id]) if params[:organization_id].present?
    matches = scope.where(slug: params[:application_slug]).to_a

    case matches.size
    when 0
      render_error :not_found, "application_not_found",
        "No application with the slug #{params[:application_slug].inspect}."
    when 1
      @application = matches.first
    else
      render_error :unprocessable_content, "ambiguous_application",
        "More than one of your organizations has an application with the slug #{params[:application_slug].inspect}. Pass organization_id.",
        organizations: Organization.where(id: matches.map(&:organization_id)).order(:name).map { |organization| {id: organization.id, name: organization.name} }
    end
  end

  def require_active_subscription
    return if community_edition?
    return if @application.organization.active_subscription?

    render_subscription_required
  end

  def set_destination
    name = (params[:destination_name] == "default") ? nil : params[:destination_name]
    @destination = @application.destinations.find_by(name: name)

    return if @destination

    render_error :not_found, "destination_not_found",
      "#{@application.display_name} has no destination named #{params[:destination_name].inspect}.",
      destinations: @application.destinations.order(:name).map(&:display_name)
  end

  # Decides and changes under a row lock, so two callers cannot both see the
  # destination free and both lock it.
  #
  # Not with_lock: that takes its row lock by calling the record's lock!, which
  # Destination overrides to mean "lock for deploys", taking a user.
  def change_lock
    held = false

    Destination.transaction do
      @destination.reload(lock: true)
      held = held_by_someone_else?
      yield unless held
    end

    held ? render_lock_held : render("destinations/show", status: :ok)
  end

  def held_by_someone_else?
    @destination.locked? && @destination.locker != current_user
  end

  def render_lock_held
    render_error :conflict, "lock_held",
      "#{@destination.display_name} is already locked by #{@destination.locked_by || "someone else"}.",
      locked_by: @destination.locked_by,
      locked_at: @destination.locked_at
  end

  def render_error(status, code, message, **details)
    render json: {error: message, code: code, **details}, status: status
  end
end
