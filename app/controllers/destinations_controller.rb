class DestinationsController < ApplicationController
  DEFAULT_DEPLOYS_LIMIT = 30
  RECENT_EVENTS = 120

  before_action :set_application
  before_action :set_destination
  before_action :require_valid_before, only: :deploys

  # GET /destinations/1
  def show; end
  # GET /destinations/1/edit
  def edit; end

  # GET /destinations/1/deploys
  def deploys
    respond_to do |format|
      format.html { @grouped_deploys = grouped_deploys }
      format.json { @deploys = completed_deploys }
    end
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

  def lock
    begin
      @destination.lock!(current_user)
    rescue Destination::AlreadyLocked => e
      unless @destination.locker == current_user
        respond_to do |format|
          format.html { redirect_to root_path, alert: e.message }
          format.json do
            render json: {
              error: e.message,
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

  def unlock
    @destination.unlock!(current_user)

    respond_to do |format|
      format.html { redirect_to root_path }
      format.json { render :show, status: :ok }
    end
  end

  private

  def grouped_deploys
    destination_events
      .limit(RECENT_EVENTS)
      .chunk_while { |newer, older| newer.version == older.version }
      .first(deploys_limit)
  end

  # Kamal's post-deploy hook is what reports a deploy finished, so one of these
  # rows is one complete deploy rather than one of its lifecycle events.
  def completed_deploys
    scope = destination_events.where(status: "post-deploy")
    scope = scope.where(recorded_at: ...before) if before

    deploys = scope.limit(deploys_limit).to_a
    @next_before = deploys.last.recorded_at if deploys.length == deploys_limit
    deploys
  end

  def destination_events
    @application.deploys
      .where(destination: @destination.name, command: :deploy)
      .order(recorded_at: :desc, id: :desc)
  end

  def before
    return @before if defined?(@before)

    @before = params[:before].present? ? Time.zone.parse(params[:before].to_s) : nil
  rescue ArgumentError
    @before = nil
  end

  # Ignoring an unparseable cursor would serve the newest page again, and a
  # caller paging back through history would never reach the end.
  def require_valid_before
    return if params[:before].blank?
    return if before

    render json: {error: "before must be an ISO 8601 time"}, status: :bad_request
  end

  def deploys_limit
    limit = params[:limit].to_i

    limit.positive? ? limit.clamp(1, DEFAULT_DEPLOYS_LIMIT) : DEFAULT_DEPLOYS_LIMIT
  end

  def set_application
    @application = if request.format.json?
                     application_for_api
                   else
                     current_organization.applications.find(params.expect(:application_id))
                   end
  end

  def application_for_api
    identifier = params[:application_id].to_s
    scope = current_user.applications
    scope = scope.where(organization_id: params[:organization_id]) if params[:organization_id].present?

    if identifier.match?(/\A\d+\z/) && (application = scope.find_by(id: identifier))
      return application
    end

    matches = scope.where(slug: identifier).to_a

    if matches.many?
      organizations = current_user.organizations.where(id: matches.map(&:organization_id)).order(:name)

      render json: {
        error: "More than one of your organizations has an application with the slug #{identifier.inspect}. Pass organization_id.",
        organizations: organizations.map { |organization| {id: organization.id, name: organization.name} }
      }, status: :unprocessable_content
      return
    end

    matches.first || raise(ActiveRecord::RecordNotFound)
  end

  def set_destination
    @destination = if request.format.json?
                     # API usage - treat 'id' parameter as destination name
                     id = params[:id] == "default" ? nil : params[:id]
                     destination = @application.destinations.find_by(name: id)

                     unless destination
                       render json: {
                         error: "Not found",
                         destinations: @application.destinations.order(:name).map(&:display_name)
                       }, status: :not_found
                     end

                     destination
                   else
                     # Web usage - treat 'id' parameter as actual ID
                     @application.destinations.find(params.expect(:id))
                   end
  end

  # Only allow a list of trusted parameters through.
  def destination_params
    params.expect(destination: %i[name url branch block_deploys auto_lock_outside_business_hours])
  end
end
