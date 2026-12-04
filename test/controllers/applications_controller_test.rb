require "test_helper"
require "helpers/basic_auth_helpers"

class ApplicationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @application = create(:application)
    @organization = @application.organization
  end

  describe "anonymous" do
    it "denies access" do
      get applications_url
      assert_redirected_to new_session_path
    end
  end

  describe "via JSON" do
    before do
      @user = create(:user)
      @organization.users << @user
    end

    test "should get applications index with valid user token for JSON requests" do
      create(:destination, application: @application, name: "production")

      get applications_url, headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok
      response_data = response.parsed_body
      assert response_data.is_a?(Array)
      first_item = response_data.first
      assert_equal @application.id, first_item["id"]
      assert_equal @application.name, first_item["name"]
      assert_equal ["production"], first_item["destinations"]
    end

    test "includes the slug and each destination's state" do
      destination = create(:destination, application: @application, name: "production")
      destination.lock!(@user)
      create(:deploy, application: @application, destination: "production", status: "post-deploy", version: "abc1234")

      get applications_url, headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok

      first_item = response.parsed_body.first
      assert_equal @application.slug, first_item["slug"]
      assert_equal @application.display_name, first_item["display_name"]

      states = first_item["destination_states"]
      assert_equal 1, states.length
      assert_equal "production", states.first["name"]
      assert states.first["locked"]
      assert_equal @user.display_name, states.first["locked_by"]
      assert_equal "abc1234", states.first.dig("latest_deploy", "version")
    end

    test "reports whether a destination blocks deploys, and reads a null column as false" do
      create(:destination, application: @application, name: "unset")
      create(:destination, application: @application, name: "blocking", block_deploys: true)
      create(:destination, application: @application, name: "permissive", block_deploys: false)

      get applications_url, headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok

      by_name = response.parsed_body.first["destination_states"].index_by { |state| state["name"] }

      # block_deploys is nullable with no default, and Deploy reads it with
      # block_deploys?, so an unset column has to serialize as false rather than
      # nil -- a caller must not have to guess what null means.
      assert_equal false, by_name.dig("unset", "block_deploys")
      assert_equal true, by_name.dig("blocking", "block_deploys")
      assert_equal false, by_name.dig("permissive", "block_deploys")
    end

    test "lists the applications of every organization the user belongs to, with their organization" do
      other = create(:organization, name: "Side project")
      other.users << @user
      hobby = create(:application, organization: other)
      create(:application) # in an organization the user is not in

      get applications_url, headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok
      by_id = response.parsed_body.index_by { |application| application["id"] }
      assert_equal [@application.id, hobby.id].sort, by_id.keys.sort
      assert_equal({"id" => other.id, "name" => "Side project"}, by_id[hobby.id]["organization"])
      assert_equal({"id" => @organization.id, "name" => @organization.name}, by_id[@application.id]["organization"])
    end

    test "is not redirected to billing when an organization needs to pay" do
      Organization.any_instance.stubs(:payment_required?).returns(true)

      get applications_url, headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok
      assert_equal [@application.id], response.parsed_body.pluck("id")
    end

    test "reports several destinations, each with its own latest deploy" do
      create(:destination, application: @application, name: "production")
      staging = create(:destination, application: @application, name: "staging")
      staging.lock!(@user)

      create(:deploy, application: @application, destination: "production", status: "post-deploy", version: "prod111")
      create(:deploy, application: @application, destination: "staging", status: "post-deploy", version: "stag222")

      get applications_url, headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok

      states = response.parsed_body.first["destination_states"]
      assert_equal %w[production staging], states.pluck("name")

      by_name = states.index_by { |d| d["name"] }
      assert_equal "prod111", by_name.dig("production", "latest_deploy", "version")
      assert_equal "stag222", by_name.dig("staging", "latest_deploy", "version")
      assert_not by_name["production"]["locked"]
      assert by_name["staging"]["locked"]
      assert_equal @user.display_name, by_name["staging"]["locked_by"]
    end

    test "creates an application in the organization named by organization_id, with its setup link" do
      assert_difference("@organization.applications.count") do
        post applications_url(format: :json), params: {
          organization_id: @organization.id, application: {name: "Billing", repository_url: "https://github.com/acme/billing"}
        }, headers: auth_headers(@user.token)
      end

      assert_response :created

      body = response.parsed_body
      application = Application.find(body["id"])
      assert_equal "billing", body["slug"]
      assert_equal "https://github.com/acme/billing", body["repository_url"]
      assert_equal @organization.id, body.dig("organization", "id")
      assert_equal [], body["destinations"]
      assert_equal setup_application_url(application, organization_id: @organization.id), body["setup_url"]
      assert_not body.key?("token")
    end

    test "creating an application does not create destinations" do
      assert_no_difference("Destination.count") do
        post applications_url(format: :json), params: {
          organization_id: @organization.id, application: {name: "Billing", destinations_attributes: [{name: "production"}]}
        }, headers: auth_headers(@user.token)
      end
    end

    test "creating an application requires organization_id, even for a user in one organization" do
      assert_no_difference("Application.count") do
        post applications_url(format: :json), params: {application: {name: "Billing"}}, headers: auth_headers(@user.token)
      end

      assert_response :bad_request
    end

    test "an application's deploy token cannot create an application" do
      assert_no_difference("Application.count") do
        post applications_url(format: :json), params: {application: {name: "Billing"}}, headers: auth_headers(@application.token)
      end

      assert_response :unauthorized
    end

    test "creates an application in another of the user's organizations" do
      other = create(:organization, name: "Another")
      other.users << @user

      post applications_url(format: :json), params: {organization_id: other.id, application: {name: "Billing"}},
        headers: auth_headers(@user.token)

      assert_response :created
      assert_equal other.id, response.parsed_body.dig("organization", "id")
    end

    test "creating an application in someone else's organization is not found" do
      other = create(:organization)

      assert_no_difference("Application.count") do
        post applications_url(format: :json), params: {organization_id: other.id, application: {name: "Billing"}},
          headers: auth_headers(@user.token)
      end

      assert_response :not_found
    end

    test "a taken slug is reported by attribute" do
      post applications_url(format: :json), params: {organization_id: @organization.id, application: {name: "Billing", slug: @application.slug}},
        headers: auth_headers(@user.token)

      assert_response :unprocessable_content
      assert_equal({"slug" => ["has already been taken"]}, response.parsed_body)
    end

    test "updating with a taken slug is reported by attribute" do
      other = create(:application, organization: @organization)

      patch application_url(other, format: :json), params: {organization_id: @organization.id, application: {slug: @application.slug}},
        headers: auth_headers(@user.token)

      assert_response :unprocessable_content
      assert_equal({"slug" => ["has already been taken"]}, response.parsed_body)
    end

    test "updating with the same new destination name twice is a 422" do
      assert_no_difference("Destination.count") do
        patch application_url(@application, format: :json), params: {
          organization_id: @organization.id,
          application: {destinations_attributes: {"0" => {name: "qa"}, "1" => {name: "qa"}}}
        }, headers: auth_headers(@user.token)
      end

      assert_response :unprocessable_content
      assert_equal({"destinations" => ["has already been taken"]}, response.parsed_body)
    end
  end

  describe "authenticated" do
    before do
      @user = create(:user)
      @organization.users << @user
      sign_in(@user.email, @user.password)
    end

    test "should get index" do
      get applications_url

      assert_response :success
    end

    test "an organization that needs to pay is still sent to billing" do
      Organization.any_instance.stubs(:payment_required?).returns(true)

      get applications_url

      assert_redirected_to billing_setup_path
    end

    test "organization_id opens a page in another of the user's organizations, without switching to it" do
      other = create(:organization, name: "Another")
      other.users << @user
      application = create(:application, organization: other)

      get setup_application_url(application, organization_id: other.id)

      assert_response :success
      assert_not_equal other.id, session[:organization_id]
    end

    test "organization_id cannot open someone else's organization" do
      application = create(:application)

      get setup_application_url(application, organization_id: application.organization_id)

      assert_response :not_found
    end

    test "should get new" do
      get new_application_url
      assert_response :success
    end

    test "should create" do
      assert_difference("Application.count") do
        post applications_url, params: {application: {name: "New App", repository_url: "https://github.com/user/repo"}}
      end
    end

    test "should show application" do
      get application_url(@application)

      assert_response :success
    end

    test "should get edit" do
      get edit_application_url(@application)

      assert_response :success
    end

    test "should update application" do
      patch application_url(@application), params: {application: {name: @application.name, repository_url: @application.repository_url}}

      assert_redirected_to edit_application_url(@application)
    end

    test "updating an application accepts nested destination attributes" do
      assert_difference("@application.destinations.count") do
        patch application_url(@application), params: {
          application: {
            name: @application.name,
            repository_url: @application.repository_url,
            destinations_attributes: {"0" => {name: "staging", branch: "main"}}
          }
        }
      end

      assert_equal "staging", @application.destinations.order(:id).last.name
    end

    test "the same new destination name twice re-renders the form" do
      assert_no_difference("Destination.count") do
        patch application_url(@application), params: {
          application: {destinations_attributes: {"0" => {name: "qa"}, "1" => {name: "qa"}}}
        }
      end

      assert_response :unprocessable_content
    end

    test "should move application up" do
      @application.update!(sort_order: 5)

      patch move_up_application_url(@application)

      assert_redirected_to applications_url
      assert_equal 4, @application.reload.sort_order
    end

    test "should move application down" do
      @application.update!(sort_order: 5)

      patch move_down_application_url(@application)

      assert_redirected_to applications_url
      assert_equal 6, @application.reload.sort_order
    end

    test "should order applications by sort_order" do
      app_b = create(:application, organization: @organization, sort_order: -1)

      get applications_url

      assert_response :success
      assert_match(/#{app_b.display_name}.*#{@application.display_name}/m, response.body)
    end

    test "should destroy application" do
      assert_difference("Application.count", -1) do
        delete application_url(@application)
      end

      assert_redirected_to applications_url
    end
  end
end
