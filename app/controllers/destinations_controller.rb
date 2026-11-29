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

  def completed_deploys
    # One row beyond the page, so a cursor is only offered when more history
    # really follows rather than whenever a page happens to fill.
    deploys = after_cursor(destination_events.completed).limit(deploys_limit + 1).to_a
    return deploys unless deploys.length > deploys_limit

    deploys = deploys.first(deploys_limit)
    @next_before = deploys.last.recorded_at
    @next_before_id = deploys.last.id
    deploys
  end

  # recorded_at alone is not unique, so a page boundary falling between rows that
  # share one would skip the rows it did not return. The cursor carries the id as
  # well and compares on the pair, matching the order the rows came back in.
  def after_cursor(scope)
    return scope unless before
    return scope.where(recorded_at: ...before) unless before_id

    scope.where(
      "deploys.recorded_at < :before OR (deploys.recorded_at = :before AND deploys.id < :before_id)",
      before: before, before_id: before_id
    )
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

  def before_id
    return @before_id if defined?(@before_id)

    value = params[:before_id].to_s
    @before_id = value.match?(/\A[1-9]\d*\z/) ? value.to_i : nil
  end

  # Ignoring an unusable cursor would serve the newest page again, and a caller
  # paging back through history would never reach the end.
  def require_valid_before
    return render_bad_cursor("before must be an ISO 8601 time") if params[:before].present? && before.nil?
    return if params[:before_id].blank? || before_id

    render_bad_cursor("before_id must be a positive integer")
  end

  def render_bad_cursor(message)
    render json: {error: message}, status: :bad_request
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
