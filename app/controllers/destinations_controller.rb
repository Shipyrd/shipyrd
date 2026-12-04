class DestinationsController < ApplicationController
  DEFAULT_DEPLOYS_LIMIT = 30

  before_action :set_application
  before_action :set_destination, except: :create

  # GET /destinations/1
  def show; end
  # GET /destinations/1/edit
  def edit; end

  # POST /applications/1/destinations.json
  def create
    respond_to do |format|
      format.json do
        attributes = params.expect(destination: %i[name branch url])
        attributes[:name] = api_destination_name(attributes[:name])

        if name_taken?(attributes[:name])
          render json: {
            error: "#{@application.display_name} already has a destination named #{attributes[:name] || "default"}.",
            destinations: destination_display_names
          }, status: :unprocessable_content
        else
          @destination = @application.destinations.create!(attributes)
          render :show, status: :created
        end
      end
    end
  end

  # GET /destinations/1/deploys
  def deploys
    recent_deploys = @application.deploys
      .where(destination: @destination.name, command: :deploy)
      .order(recorded_at: :desc)
      .limit(120)

    @grouped_deploys = recent_deploys.chunk_while do |a, b|
      a.version == b.version
    end.first(deploys_limit)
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
        organizations: organization_choices(organizations)
      }, status: :unprocessable_content
      return
    end

    matches.first || raise(ActiveRecord::RecordNotFound)
  end

  def set_destination
    @destination = if request.format.json?
                     # API usage - treat 'id' parameter as destination name
                     destination = @application.destinations.find_by(name: api_destination_name(params[:id]))

                     unless destination
                       render json: {
                         error: "Not found",
                         destinations: destination_display_names
                       }, status: :not_found
                     end

                     destination
                   else
                     # Web usage - treat 'id' parameter as actual ID
                     @application.destinations.find(params.expect(:id))
                   end
  end

  def api_destination_name(name)
    name.blank? || name == "default" ? nil : name
  end

  def name_taken?(name)
    @application.destinations.exists?(name: name.nil? ? [nil, ""] : name)
  end

  def destination_display_names
    @application.destinations.order(:name).map(&:display_name)
  end

  # Only allow a list of trusted parameters through.
  def destination_params
    params.expect(destination: %i[name url branch block_deploys auto_lock_outside_business_hours])
  end
end
