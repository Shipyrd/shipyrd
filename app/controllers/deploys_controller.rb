# frozen_string_literal: true

class DeploysController < ApplicationController
  before_action :ensure_json_format

  # POST /deploys or /deploys.json
  def create
    @deploy = @application.deploys.new(deploy_params)

    if @deploy.save
      render :show, status: :created
    else
      render json: {errors: @deploy.errors}, status: :unprocessable_content
    end
  end

  private

  def ensure_json_format
    return if request.format.json?

    render json: {error: "Only JSON format is supported"}, status: :not_acceptable
  end

  def deploy_params
    params.expect(
      deploy: %i[recorded_at
                 status
                 performer
                 commit_message
                 version
                 service_version
                 service
                 hosts
                 command
                 subcommand
                 destination
                 role
                 runtime]
    )
  end
end
