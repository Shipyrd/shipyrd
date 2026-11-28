# frozen_string_literal: true

class ApplicationsController < ApplicationController
  skip_before_action :check_email_verification, only: %i[index new create]
  before_action :check_payment_required, unless: -> { request.format.json? }
  before_action :set_application, only: %i[show edit update destroy setup move_up move_down]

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
    @application = current_organization.applications.new(application_params)

    respond_to do |format|
      if @application.save
        format.html { redirect_to application_url(@application), notice: "Application was successfully created." }
        format.json { render :show, status: :created, location: @application }
      else
        format.html { render :new, status: :unprocessable_content }
        format.json { render json: @application.errors, status: :unprocessable_content }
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
        format.json { render json: @application.errors, status: :unprocessable_content }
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

  def check_payment_required
    redirect_to billing_setup_path if current_organization.payment_required?
  end

  def set_application
    @application = current_organization.applications.find(params.expect(:id))
  end

  # Only allow a list of trusted parameters through.
  def application_params
    # destinations_attributes is doubly nested on purpose. A single-bracket filter
    # means "a hash with these scalar keys", which empties the index-keyed hash the
    # nested form submits and drops an array of hashes outright; the doubled form
    # accepts both, exactly as require(...).permit(...) did.
    params.expect(
      application: [:name,
                    :slug,
                    :repository_url,
                    {destinations_attributes: [%i[id name branch url _destroy]]}]
    )
  end
end
