class DestinationsController < ApplicationController
  DEFAULT_DEPLOYS_LIMIT = 30
  MAX_EVENTS_PER_RUN = 10
  MINIMUM_COMMIT_LENGTH = 7
  COMMIT_FORMAT = /\A[0-9a-f]{#{MINIMUM_COMMIT_LENGTH},64}\z/

  before_action :set_application
  before_action :set_destination
  before_action :require_valid_commit, only: :deploys

  # GET /destinations/1
  def show; end
  # GET /destinations/1/edit
  def edit; end

  # GET /destinations/1/deploys
  def deploys
    @commit = commit_filter
    @include_events = ActiveModel::Type::Boolean.new.cast(params[:events])
    @current_event_id = destination_events.pick(:id)
    @grouped_deploys = deploy_runs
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

  def deploy_runs
    events = scanned_events
    runs = events.chunk_while { |newer, older| newer.version == older.version }.to_a
    runs = runs[0...-1] if events.length == scan_limit && runs.many?
    runs = runs.select { |run| run.first.version.to_s.downcase.start_with?(@commit) } if @commit

    runs.first(deploys_limit)
  end

  # Every event of a matching run carries the matching version, so the oldest and
  # newest matches bound every row needed to group them. Anchoring the scan there
  # rather than at the top of history is what lets an old commit be found at all.
  def scanned_events
    scope = destination_events

    if @commit
      return [] if commit_event_window.nil?

      scope = scope.where(recorded_at: commit_event_window)
    end

    scope.limit(scan_limit).to_a
  end

  def destination_events
    @application.deploys
      .where(destination: @destination.name, command: :deploy)
      .order(recorded_at: :desc, id: :desc)
  end

  def commit_event_window
    return @commit_event_window if defined?(@commit_event_window)

    newest = matching_events.maximum(:recorded_at)
    @commit_event_window = newest && (matching_events.minimum(:recorded_at)..newest)
  end

  def matching_events
    destination_events.where("version LIKE ?", "#{Deploy.sanitize_sql_like(@commit)}%")
  end

  def scan_limit
    deploys_limit * MAX_EVENTS_PER_RUN
  end

  def commit_filter
    commit = params[:commit].to_s.strip.downcase

    commit if commit.match?(COMMIT_FORMAT)
  end

  def require_valid_commit
    return if params[:commit].blank?
    return if commit_filter

    render json: {
      error: "commit must be #{MINIMUM_COMMIT_LENGTH} to 64 hexadecimal characters"
    }, status: :bad_request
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
