class DestinationsController < ApplicationController
  DEFAULT_PER_PAGE = 30
  MAX_PER_PAGE = 100
  RECENT_EVENTS = 120

  before_action :set_application
  before_action :set_destination, except: :create

  # GET /destinations/1
  def show; end
  # GET /destinations/1/edit
  def edit; end

  def create
    respond_to do |format|
      format.json do
        @destination = @application.destinations.new(api_params)

        if @destination.save
          render :show, status: :created
        else
          render json: @destination.errors, status: :unprocessable_content
        end
      rescue ActiveRecord::RecordNotUnique
        @destination.errors.add(:name, :taken)
        render json: @destination.errors, status: :unprocessable_content
      end
    end
  end

  # GET /destinations/1/deploys
  def deploys
    respond_to do |format|
      format.html { @grouped_deploys = grouped_deploys }
      format.json do
        @deploys = completed_deploys
        paginate_deploys
      end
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
      .first(DEFAULT_PER_PAGE)
  end

  def completed_deploys
    destination_events.completed.offset((page - 1) * per_page).limit(per_page).to_a
  end

  def destination_events
    @application.deploys
      .where(destination: @destination.name, command: :deploy)
      .order(recorded_at: :desc, id: :desc)
  end

  def page
    @page ||= [params[:page].to_i, 1].max
  end

  def per_page
    @per_page ||= begin
      requested = params[:per_page].to_i
      requested.positive? ? requested.clamp(1, MAX_PER_PAGE) : DEFAULT_PER_PAGE
    end
  end

  # Which pages exist travels in the Link header rather than the body, so the
  # body stays a plain list of deploys.
  def paginate_deploys
    last_page = [(destination_events.completed.count.to_f / per_page).ceil, 1].max
    links = []
    links << page_link(page - 1, "prev") if page > 1
    links << page_link(page + 1, "next") if page < last_page
    links << page_link(last_page, "last") if page < last_page
    links << page_link(1, "first") if page > 1

    response.headers["Link"] = links.join(", ") if links.any?
  end

  # organization_id has to travel with the link: without it a slug that several
  # of the caller's organizations share stops resolving, and following the link
  # would answer 422 after the first request succeeded.
  def page_link(number, rel)
    url = deploys_application_destination_url(
      params[:application_id], params[:id], format: :json, page: number, per_page: per_page,
      organization_id: params[:organization_id].presence
    )

    %(<#{url}>; rel="#{rel}")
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

  def api_params
    params.fetch(:destination, {}).permit(:name, :branch, :url)
  end

  # Only allow a list of trusted parameters through.
  def destination_params
    params.expect(destination: %i[name url branch block_deploys auto_lock_outside_business_hours])
  end
end
