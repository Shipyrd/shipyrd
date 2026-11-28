class DestinationsController < ApplicationController
  DEFAULT_DEPLOYS_LIMIT = 30

  before_action :set_application
  before_action :set_destination

  # GET /destinations/1/edit
  def edit
  end

  # GET /destinations/1
  def show
  end

  # GET /destinations/1/deploys
  def deploys
    recent_deploys = @application.deploys
      .where(destination: @destination.name, command: :deploy)
      .order(recorded_at: :desc)
      .limit(120)

    @grouped_deploys = recent_deploys.chunk_while { |a, b|
      a.version == b.version
    }.first(deploys_limit)
  end

  # PATCH/PUT /destinations/1 or /destinations/1.json
  def update
    respond_to do |format|
      if @destination.update(destination_params)
        format.html { redirect_to application_destination_path(@application, @destination), notice: "Destination was successfully updated." }
      else
        format.html { render :edit, status: :unprocessable_content }
      end
    end
  end

  def destroy
    @destination.destroy!
    redirect_to edit_application_path(@application), notice: "Destination was successfully deleted."
  end

  # Someone else's lock is refused, not taken over: it is theirs to release.
  # Locking a destination you already hold changes nothing and does not notify
  # again. Destination#lock! checks under a row lock shared with Slack, so no
  # two callers can both see it free and both lock it.
  def lock
    begin
      @destination.lock!(current_user)
    rescue Destination::AlreadyLocked
      # Your own lock again is already what you asked for. Anyone else's is not.
      unless @destination.locker == current_user
        message = "#{@destination.display_name} is already locked by #{@destination.locked_by || "someone else"}."

        respond_to do |format|
          format.html { redirect_to root_path, alert: message }
          format.json do
            render json: {
              error: message,
              code: "lock_held",
              locked_by: @destination.locked_by,
              locked_at: @destination.locked_at
            }, status: :conflict
          end
        end
        return
      end
    end

    respond_to do |format|
      format.html { redirect_to root_path }
      format.json { render :show, status: :ok }
    end
  end

  # Anyone on the team can unlock, whoever holds the lock. A destination that is
  # not locked is left alone and answers the same, so nothing is notified
  # twice, even for two unlocks at once.
  def unlock
    begin
      @destination.unlock!(current_user)
    rescue Destination::NotLocked
      # Not locked is already what was asked for, so it answers the same.
    end

    respond_to do |format|
      format.html { redirect_to root_path }
      format.json { render :show, status: :ok }
    end
  end

  private

  def deploys_limit
    limit = params[:limit].to_i

    limit.positive? ? limit.clamp(1, DEFAULT_DEPLOYS_LIMIT) : DEFAULT_DEPLOYS_LIMIT
  end

  def set_application
    @application = if request.format.json?
      application_for_api
    else
      current_organization.applications.find(params[:application_id])
    end
  end

  # A JSON caller names the application by slug, or by id as before, and can
  # reach any of their organizations' applications. A slug is unique within an
  # organization, not across them, so one found in several is refused rather
  # than guessed; organization_id picks one.
  def application_for_api
    identifier = params[:application_id].to_s
    scope = Application.where(organization: current_user.organizations)
    scope = scope.where(organization_id: params[:organization_id]) if params[:organization_id].present?

    # An all-digits identifier is an id first, as it always was, so an existing
    # caller is never redirected to an application whose slug happens to be a
    # number. Only an all-digits one: find_by(id: "42-missing") would read 42.
    if identifier.match?(/\A\d+\z/) && (application = scope.find_by(id: identifier))
      return application
    end

    matches = scope.where(slug: identifier).to_a
    return matches.first if matches.one?

    if matches.many?
      # Only the organizations that have this slug: the others are no use as an
      # organization_id here.
      organizations = current_user.organizations.where(id: matches.map(&:organization_id)).order(:name)

      render json: {
        error: "More than one of your organizations has an application with the slug #{identifier.inspect}. Pass organization_id.",
        code: "ambiguous_application",
        organizations: organizations.map { |organization| {id: organization.id, name: organization.name} }
      }, status: :unprocessable_content
    else
      # The same {"error": "Not found"} as before, plus a code saying what.
      render json: {error: "Not found", code: "application_not_found"}, status: :not_found
    end

    nil
  end

  def set_destination
    @destination = if request.format.json?
      # API usage - treat 'id' parameter as destination name
      id = (params[:id] == "default") ? nil : params[:id]
      destination = @application.destinations.find_by(name: id)

      # The same {"error": "Not found"} as before, plus a code saying what, and
      # the destinations that do exist.
      unless destination
        render json: {
          error: "Not found",
          code: "destination_not_found",
          destinations: @application.destinations.order(:name).map(&:display_name)
        }, status: :not_found
      end

      destination
    else
      # Web usage - treat 'id' parameter as actual ID
      @application.destinations.find(params[:id])
    end
  end

  # Only allow a list of trusted parameters through.
  def destination_params
    params.require(:destination).permit(:name, :url, :branch, :block_deploys, :auto_lock_outside_business_hours)
  end
end
