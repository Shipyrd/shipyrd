# frozen_string_literal: true

require "test_helper"
require "helpers/basic_auth_helpers"

class DeploysControllerTest < ActionDispatch::IntegrationTest
  describe "with api key" do
    setup do
      @application = create(:application)
      @token = @application.token
    end

    test "with invalid API key" do
      assert_no_difference("Deploy.count") do
        post deploys_url,
          params: {
            format: :json,
            deploy: {
              command: "deploy",
              recorded_at: Time.zone.now,
              performer: "nick",
              version: "123456",
              service_version: "potato@123456",
              status: "pre-build"
            }

          },
          headers: auth_headers("invalid")

        assert_response :unauthorized
      end
    end

    it "fails when missing deploy details" do
      post deploys_url,
        params: {
          format: :json,
          command: "deploy",
          performer: "nick",
          status: "pre-connect"
        },
        headers: auth_headers(@token)

      assert_response :bad_request
    end

    it "fails when missing required information" do
      post deploys_url,
        params: {
          format: :json,
          deploy: {
            command: "deploy",
            performer: "nick",
            status: "pre-connect"
          }
        },
        headers: auth_headers(@token)

      assert_response :unprocessable_content

      response_data = response.parsed_body
      assert response_data["errors"]
    end

    describe "bare minimum information" do
      let(:params) do
        {
          format: :json,
          deploy: {
            command: "deploy",
            recorded_at: Time.zone.now,
            performer: "nick",
            version: "123456",
            service_version: "potato@123456",
            status: "pre-build"
          }
        }
      end

      test "should create deploy" do
        assert_difference("Deploy.count") do
          post deploys_url,
            params: params,
            headers: auth_headers(@token)
        end

        assert_response :created
        assert_equal @application, Deploy.last.application
      end

      test "fails when deploy blocking is enabled" do
        destination = @application.destinations.create!
        destination.update(block_deploys: true)
        destination.lock!(create(:user))

        assert_no_difference("Deploy.count") do
          post deploys_url,
            params: params,
            headers: auth_headers(@token)
        end

        assert_response :unprocessable_content

        response_data = response.parsed_body
        assert response_data["errors"].key?("lock")
      end
    end

    test "should create deploy with full information" do
      assert_difference("Deploy.count") do
        post deploys_url,
          params: {
            format: :json,
            deploy: {
              command: "app",
              subcommand: "exec",
              recorded_at: Time.zone.now,
              performer: "nick",
              commit_message: "New fancy things",
              version: "123456",
              service_version: "potato@123456",
              status: "pre-build",
              hosts: "127.0.0.1",
              destination: "production",
              role: "web",
              runtime: 120
            }

          },
          headers: auth_headers(@token)
      end

      assert_response :created
      assert_equal @application, Deploy.last.application
    end

    # Mirrors what shipyrd-gem actually puts on the wire: the literal
    # /deploys.json path, a canonical `Bearer` header and a raw JSON body --
    # not form params like the tests above. People are running that gem, so its
    # contract is pinned here rather than only in its own mocked tests.
    # See lib/shipyrd/client.rb#trigger in Shipyrd/shipyrd-gem.
    test "accepts the request shipyrd-gem sends" do
      body = {
        deploy: {
          status: "pre-deploy",
          recorded_at: Time.zone.now.iso8601,
          performer: "https://github.com/nickhammond",
          commit_message: "Ship it",
          version: "abc1234",
          service_version: "shipyrd@abc1234",
          hosts: "127.0.0.1",
          command: "deploy",
          subcommand: nil,
          role: "web",
          destination: "production",
          runtime: 42
        }
      }

      assert_difference("Deploy.count") do
        post "/deploys.json",
          params: body.to_json,
          headers: {
            "Authorization" => "Bearer #{@token}",
            "Content-Type" => "application/json"
          }
      end

      assert_response :created
      assert_equal @application, Deploy.last.application
    end

    # The gem raises DestinationBlocked off `errors.lock` in this exact shape.
    test "reports a locked destination the way shipyrd-gem reads it" do
      destination = @application.destinations.create!(name: "production")
      destination.update!(block_deploys: true)
      destination.lock!(create(:user))

      post "/deploys.json",
        params: {deploy: {
          status: "pre-deploy",
          recorded_at: Time.zone.now.iso8601,
          performer: "nick",
          version: "abc1234",
          service_version: "shipyrd@abc1234",
          command: "deploy",
          destination: "production"
        }}.to_json,
        headers: {
          "Authorization" => "Bearer #{@token}",
          "Content-Type" => "application/json"
        }

      assert_response :unprocessable_content
      assert response.parsed_body.dig("errors", "lock").present?
    end

    test "should reject non-JSON requests" do
      post deploys_url,
        params: {
          deploy: {
            command: "deploy",
            recorded_at: Time.zone.now,
            performer: "test",
            version: "123456",
            service_version: "test@123456",
            status: "pre-build"
          }
        },
        headers: auth_headers(@token)

      assert_response :not_acceptable
      response_data = response.parsed_body
      assert_equal "Only JSON format is supported", response_data["error"]
    end
  end
end
