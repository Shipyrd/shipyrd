class ApplicationsController < ApplicationController
  skip_before_action :check_email_verification, only: %i[index new create]
  before_action :set_application_in_its_organization, only: :setup
  before_action :check_payment_required, unless: -> { request.format.json? }
  before_action :set_application, only: %i[show edit update destroy move_up move_down]

  # GET /applications or /applications.json
  def index
    applications = if request.format.json? && params[:organization_id].blank?
                     current_user.applications.includes(:organization)
                   else
                     current_organization.applications
                   end

    @applications = applications.order(sort_order: :asc, created_at: :desc)
  end

  # GET /applications/1 or /applications/1.json
  def show; end

  def new
    @application = current_organization.applications.new
  end

  # GET /applications/1/edit
  def edit; end

  def create
    return render_organization_required if organization_required?

    @application = current_organization.applications.new(application_params)
    @application.destinations.each { |destination| destination.name = Destination.name_from_api(destination.name) } if json_request?

    respond_to do |format|
      if @application.save
        format.html { redirect_to application_url(@application), notice: "Application was successfully created." }
        format.json { render :show, status: :created, location: @application }
      else
        format.html { render :new, status: :unprocessable_content }
        format.json { render_validation_errors(@application) }
      end
    end
  end

  # GET /applications/1/setup
  def setup; end

  # PATCH/PUT /applications/1 or /applications/1.json
  def update
    respond_to do |format|
      if @application.update(application_params)
        format.html { redirect_to edit_application_url(@application), notice: "Application was successfully updated." }
        format.json { render :show, status: :ok, location: @application }
      else
        format.html { render :edit, status: :unprocessable_content }
        format.json { render_validation_errors(@application) }
      end
    end
  end

  def move_up
    @application.decrement!(:sort_order)
    redirect_to applications_url
  end

  def move_down
    @application.increment!(:sort_order)
    redirect_to applications_url
  end

  # DELETE /applications/1 or /applications/1.json
  def destroy
    @application.destroy!

    respond_to do |format|
      format.html { redirect_to applications_url, notice: "Application was successfully destroyed." }
      format.json { head :no_content }
    end
  end

  private

  def organization_required?
    @current_api_user.present? && params[:organization_id].blank? && current_user.organizations.many?
  end

  def render_organization_required
    render json: {
      error: "You belong to more than one organization. Pass organization_id.",
      organizations: organization_choices(current_user.organizations.order(:name))
    }, status: :unprocessable_content
  end

  def check_payment_required
    redirect_to billing_setup_path if current_organization.payment_required?
  end

  def set_application
    @application = current_organization.applications.find(params.expect(:id))
  end

  def set_application_in_its_organization
    @application = current_user.applications.find(params.expect(:id))
    session[:organization_id] = @application.organization_id
    @current_organization = @application.organization
  end

  # Only allow a list of trusted parameters through.
  def application_params
    params.expect(
      application: [:name,
                    :slug,
                    :repository_url,
                    {destinations_attributes: [%i[id name branch url _destroy]]}]
    )
  end
end
