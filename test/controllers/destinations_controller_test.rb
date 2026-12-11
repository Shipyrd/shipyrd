require "test_helper"
require "helpers/basic_auth_helpers"

class DestinationsControllerTest < ActionDispatch::IntegrationTest
  setup do
    @destination = create(:destination, name: "production")
    @application = @destination.application
    @organization = @application.organization
  end

  describe "anonymous" do
    it "denies access" do
      get application_destination_path(@application, @destination)

      assert_redirected_to new_session_path
    end
  end

  describe "authenticated" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
      sign_in(@user.email, @user.password)
    end

    test "get edit" do
      get edit_application_destination_path(@application, @destination)

      assert_response :success
    end

    test "get show" do
      get application_destination_path(@application, @destination)

      assert_response :success
    end

    test "update destination" do
      patch application_destination_path(@application, @destination), params: {destination: {branch: @destination.branch, name: @destination.name, url: @destination.url}}

      assert_redirected_to application_destination_path(@application, @destination)
    end

    test "lock" do
      patch lock_application_destination_path(@application, @destination)

      assert @destination.reload.locked?
      assert_redirected_to root_path
    end

    test "unlock" do
      @destination.lock!(@user)

      delete unlock_application_destination_path(@application, @destination)

      assert_not @destination.reload.locked?
      assert_redirected_to root_path
    end

    test "get deploys" do
      get deploys_application_destination_path(@application, @destination)

      assert_response :success
    end

    test "get deploys with deploy records" do
      create(:deploy, application: @application, destination: @destination.name, status: "pre-deploy", performer: @user.username, version: "abc1234")
      create(:deploy, application: @application, destination: @destination.name, status: "post-deploy", performer: @user.username, version: "abc1234", runtime: 45)

      get deploys_application_destination_path(@application, @destination)

      assert_response :success
    end
  end

  describe "API functionality" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "should get show with destination name via API" do
      @destination.lock!(@user)
      create(:deploy, application: @application, destination: @destination.name, status: "post-deploy", performer: @user.username, version: "123456", role: "web", runtime: 120, commit_message: "Test commit")

      get application_destination_path(@application, @destination.name),
        headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok
      response_data = response.parsed_body
      assert_equal @application.name, response_data["application_name"]
      assert_equal @destination.name, response_data["name"]
      assert_not_nil response_data["locked_at"]
      assert_equal @user.display_name, response_data["locked_by"]
      assert_includes response_data.keys, "on_deck_url"

      latest_deploy = response_data["latest_deploy"]
      assert_equal @destination.latest_deploy.status, latest_deploy["status"]
      assert_equal @destination.latest_deploy.performer, latest_deploy["performer"]
      assert_equal @destination.latest_deploy.version, latest_deploy["version"]
      assert_equal @destination.latest_deploy.role, latest_deploy["role"]
      assert_equal @destination.latest_deploy.runtime, latest_deploy["runtime"]
      assert_equal @destination.latest_deploy.commit_message, latest_deploy["commit_message"]
      assert_includes latest_deploy.keys, "compare_url"
    end

    test "should lock destination with destination name via API" do
      patch lock_application_destination_path(@application, @destination.name),
        headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok
      response_data = response.parsed_body
      assert_equal @destination.name, response_data["name"]
      assert_not_nil response_data["locked_at"]
      assert_equal @user.display_name, response_data["locked_by"]

      @destination.reload
      assert @destination.locked?
      assert_equal @user, @destination.locker
    end

    test "should unlock destination with destination name via API" do
      @destination.lock!(@user)

      delete unlock_application_destination_path(@application, @destination.name),
        headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :ok
      response_data = response.parsed_body
      assert_equal @destination.name, response_data["name"]
      assert_nil response_data["locked_at"]
      assert_nil response_data["locked_by"]

      @destination.reload
      assert_not @destination.locked?
    end

    test "should return 404 for non-existent destination name" do
      patch lock_application_destination_path(@application, "nonexistent"),
        headers: {Authorization: "Bearer #{@user.token}", Accept: "application/json"}

      assert_response :not_found
      response_data = response.parsed_body
      assert_equal "Not found", response_data["error"]
    end
  end
  describe "paginated deploy history via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "returns a list of the completed deploys, newest first" do
      deploy_event(version: "aaa111", status: "pre-deploy", recorded_at: 4.minutes.ago)
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 3.minutes.ago, runtime: 42)
      deploy_event(version: "bbb222", status: "post-deploy", recorded_at: 2.minutes.ago, commit_message: "Latest work")

      get_deploys

      assert_response :ok

      body = response.parsed_body
      assert_kind_of Array, body
      assert_equal %w[bbb222 aaa111], body.pluck("version")
      assert_equal 42, body.last["runtime"]
      assert_equal "Latest work", body.first["commit_message"]
      assert_equal "production", body.first["destination"]
      # No url: /deploys/:id needs an application token, not the user token this
      # endpoint takes, so a link from here would not resolve.
      assert_not body.first.key?("url")
    end

    test "leaves out the lifecycle events of an unfinished deploy" do
      deploy_event(version: "aaa111", status: "pre-connect", recorded_at: 4.minutes.ago)
      deploy_event(version: "aaa111", status: "pre-build", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa111", status: "pre-deploy", recorded_at: 2.minutes.ago)

      get_deploys

      assert_response :ok
      assert_empty response.parsed_body
    end

    test "reports a redeployed version as its own entry" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "bbb222", status: "post-deploy", recorded_at: 2.minutes.ago)
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys

      assert_response :ok
      assert_equal %w[aaa111 bbb222 aaa111], response.parsed_body.pluck("version")
    end

    test "pages with page and per_page, seeing every deploy once" do
      5.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (10 - i).minutes.ago) }

      assert_equal %w[v4 v3], get_deploys(per_page: 2, page: 1).pluck("version")
      assert_equal %w[v2 v1], get_deploys(per_page: 2, page: 2).pluck("version")
      assert_equal %w[v0], get_deploys(per_page: 2, page: 3).pluck("version")
    end

    test "pages through deploys sharing a recorded_at without skipping any" do
      shared = 5.minutes.ago.change(usec: 0)
      deploy_event(version: "newest0", status: "post-deploy", recorded_at: 2.minutes.ago.change(usec: 0))
      deploy_event(version: "tie_a00", status: "post-deploy", recorded_at: shared)
      deploy_event(version: "tie_b00", status: "post-deploy", recorded_at: shared)
      deploy_event(version: "oldest0", status: "post-deploy", recorded_at: 9.minutes.ago.change(usec: 0))

      seen = (1..2).flat_map { |page| get_deploys(per_page: 2, page: page).pluck("version") }

      assert_equal %w[newest0 tie_b00 tie_a00 oldest0], seen
    end

    test "a page beyond the last one is empty rather than an error" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys(page: 9)

      assert_response :ok
      assert_empty response.parsed_body
    end

    test "defaults to the first page of thirty, clamping per_page to a hundred" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      [{}, {page: 0}, {page: "banana"}, {per_page: 0}, {per_page: "banana"}, {per_page: 9999}].each do |params|
        get_deploys(**params)

        assert_response :ok, params.inspect
        assert_equal ["aaa111"], response.parsed_body.pluck("version"), params.inspect
      end
    end

    test "links to the next and last pages, and back to the previous and first" do
      5.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (10 - i).minutes.ago) }

      get_deploys(per_page: 2, page: 1)
      links = parse_link_header

      assert_nil links["prev"]
      assert_nil links["first"]
      assert_match "page=2", links.fetch("next")
      assert_match "page=3", links.fetch("last")
      assert_match "per_page=2", links.fetch("next")

      get_deploys(per_page: 2, page: 2)
      links = parse_link_header

      assert_match "page=1", links.fetch("prev")
      assert_match "page=1", links.fetch("first")
      assert_match "page=3", links.fetch("next")
    end

    test "links keep organization_id, so a slug shared by two organizations still resolves" do
      other = create(:organization)
      other.memberships.create(user: @user)
      create(:application, organization: other, name: @application.name)

      assert_equal 2, @user.applications.where(slug: @application.slug).count

      get deploys_application_destination_path(@application.slug, @destination.name, format: :json),
        params: {per_page: 1, organization_id: @organization.id},
        headers: auth_headers(@user.token)

      assert_response :ok

      2.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (5 - i).minutes.ago) }

      get deploys_application_destination_path(@application.slug, @destination.name, format: :json),
        params: {per_page: 1, organization_id: @organization.id},
        headers: auth_headers(@user.token)

      assert_response :ok
      following = parse_link_header.fetch("next")
      assert_match "organization_id=#{@organization.id}", following

      get URI(following).request_uri, headers: auth_headers(@user.token)

      assert_response :ok
      assert_equal ["v0"], response.parsed_body.pluck("version")
    end

    test "omits the link header when every deploy fits on one page" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys

      assert_response :ok
      assert_nil response.headers["Link"]
    end

    test "excludes other destinations" do
      create(:destination, application: @application, name: "staging")
      create(:deploy, application: @application, destination: "staging", version: "staging1", status: "post-deploy")
      deploy_event(version: "prod1", status: "post-deploy")

      get_deploys

      assert_response :ok
      assert_equal ["prod1"], response.parsed_body.pluck("version")
    end

    test "404s for another organization's application" do
      other = create(:destination, name: "production")

      get deploys_application_destination_path(other.application, "production", format: :json),
        headers: auth_headers(@user.token)

      assert_response :not_found
    end

    test "a destination with a blank name is addressed as default" do
      destination = create(:destination, application: @application, name: nil)
      create(:deploy, application: @application, destination: nil, version: "default1", status: "post-deploy")

      assert destination.default?

      get deploys_application_destination_path(@application, "default", format: :json),
        headers: auth_headers(@user.token)

      assert_response :ok
      assert_equal ["default1"], response.parsed_body.pluck("version")
    end
  end

  describe "destination state via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "reports lock and business-hours state" do
      get application_destination_path(@application, @destination.name, format: :json),
        headers: auth_headers(@user.token)

      assert_response :ok

      body = response.parsed_body
      assert_equal "production", body["display_name"]
      assert_equal "main", body["branch"]
      assert_not body["locked"]
      assert_not body["auto_lock_outside_business_hours"]
      assert_not body["outside_business_hours"]
    end

    test "a destination with a blank name reports as default" do
      destination = create(:destination, application: @application, name: nil)

      assert destination.default?

      get application_destination_path(@application, "default", format: :json),
        headers: auth_headers(@user.token)

      assert_response :ok
      assert_equal "default", response.parsed_body["display_name"]
    end
  end

  describe "creating a destination via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "creates a destination on the application named by its slug" do
      assert_difference("@application.destinations.count") do
        create_destination(@application.slug, name: "staging", branch: "develop")
      end

      assert_response :created
      assert_equal "staging", response.parsed_body["name"]
      assert_equal "develop", response.parsed_body["branch"]
      assert_not response.parsed_body["locked"]
    end

    test "finds the application by its id too" do
      create_destination(@application.id, name: "staging")

      assert_response :created
      assert_equal "staging", @application.destinations.order(:id).last.name
    end

    test "a null name creates the default destination" do
      create_destination(@application.slug, name: nil)

      assert_response :created
      assert_equal "default", response.parsed_body["display_name"]
      assert @application.destinations.order(:id).last.default?
    end

    test "an empty destination creates the default destination" do
      create_destination(@application.slug)

      assert_response :created
      assert @application.destinations.order(:id).last.default?
    end

    test "refuses a name the application already has" do
      assert_no_difference("Destination.count") do
        create_destination(@application.slug, name: "production")
      end

      assert_response :unprocessable_content
      assert_equal({"name" => ["has already been taken"]}, response.parsed_body)
    end

    test "a name another request created after validation still gets a 422" do
      Destination.any_instance.stubs(:valid?).returns(true)

      assert_no_difference("Destination.count") do
        create_destination(@application.slug, name: "production")
      end

      assert_response :unprocessable_content
      assert_equal({"name" => ["has already been taken"]}, response.parsed_body)
    end

    test "refuses a second default destination" do
      create(:destination, application: @application, name: nil)

      assert_no_difference("Destination.count") do
        create_destination(@application.slug, name: nil)
      end

      assert_response :unprocessable_content
      assert_equal({"name" => ["has already been taken"]}, response.parsed_body)
    end

    test "404s for an unknown application" do
      create_destination("nope", name: "staging")

      assert_response :not_found
    end

    test "404s for another organization's application, by slug or id" do
      other = create(:application)

      assert_no_difference("Destination.count") do
        create_destination(other.slug, name: "staging")
        assert_response :not_found

        create_destination(other.id, name: "staging")
        assert_response :not_found
      end
    end

    test "goes on the application's own organization, whichever of the user's organizations that is" do
      other = create(:application)
      other.organization.memberships.create(user: @user)

      create_destination(other.id, name: "staging")

      assert_response :created
      assert_equal ["staging"], other.destinations.pluck(:name)
    end

    test "asks which application when the slug is in several of the user's organizations" do
      twin = create(:application, slug: @application.slug)
      twin.organization.memberships.create(user: @user)

      assert_no_difference("Destination.count") do
        create_destination(@application.slug, name: "staging")
      end

      assert_response :unprocessable_content
      assert_equal 2, response.parsed_body["organizations"].size
    end

    test "organization_id cannot reach an organization the user does not belong to" do
      other = create(:application, slug: @application.slug)

      assert_no_difference("Destination.count") do
        create_destination(@application.slug, name: "staging", organization_id: other.organization_id)
        assert_response :not_found

        create_destination(other.id, name: "staging", organization_id: other.organization_id)
        assert_response :not_found
      end
    end

    test "an application's deploy token cannot create a destination" do
      assert_no_difference("Destination.count") do
        create_destination(@application.slug, name: "staging", token: @application.token)
      end

      assert_response :unauthorized
    end

    test "no token cannot create a destination" do
      assert_no_difference("Destination.count") do
        post application_destinations_path(@application.slug, format: :json), params: {destination: {name: "staging"}}
      end

      assert_response :unauthorized
    end
  end

  private

  def create_destination(application, organization_id: nil, token: @user.token, **destination)
    post application_destinations_path(application, format: :json),
      params: {destination: destination, organization_id: organization_id}.compact,
      headers: auth_headers(token), as: :json
  end

  def deploy_event(**attributes)
    create(:deploy, application: @application, destination: @destination.name, **attributes)
  end

  def parse_link_header
    (response.headers["Link"] || "").split(",").each_with_object({}) do |part, links|
      url, rel = part.strip.match(/\A<(.+)>; rel="(.+)"\z/)&.captures
      links[rel] = url if rel
    end
  end

  def get_deploys(**params)
    get deploys_application_destination_path(@application, @destination.name, format: :json),
      params: params,
      headers: auth_headers(@user.token)

    response.parsed_body
  end
end
