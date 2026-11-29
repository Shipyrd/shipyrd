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

    test "returns one row per completed deploy, newest first" do
      deploy_event(version: "aaa111", status: "pre-deploy", recorded_at: 4.minutes.ago)
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 3.minutes.ago, runtime: 42)
      deploy_event(version: "bbb222", status: "post-deploy", recorded_at: 2.minutes.ago, commit_message: "Latest work")

      get_deploys

      assert_response :ok

      body = response.parsed_body
      assert_equal @application.slug, body.dig("application", "slug")
      assert_equal "production", body["destination"]
      assert_equal %w[bbb222 aaa111], body["deploys"].pluck("version")
      assert_equal 42, body["deploys"].last["runtime"]
      assert_equal "Latest work", body["deploys"].first["commit_message"]
    end

    test "leaves out the lifecycle events of an unfinished deploy" do
      deploy_event(version: "aaa111", status: "pre-connect", recorded_at: 4.minutes.ago)
      deploy_event(version: "aaa111", status: "pre-build", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa111", status: "pre-deploy", recorded_at: 2.minutes.ago)

      get_deploys

      assert_response :ok
      assert_empty response.parsed_body["deploys"]
    end

    test "reports a redeployed version as its own row" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "bbb222", status: "post-deploy", recorded_at: 2.minutes.ago)
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys

      assert_response :ok
      assert_equal %w[aaa111 bbb222 aaa111], response.parsed_body["deploys"].pluck("version")
    end

    test "pages back through history with the cursor it returns" do
      5.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (10 - i).minutes.ago.change(usec: 0)) }

      get_deploys(limit: 2)

      assert_response :ok
      first_page = response.parsed_body
      assert_equal %w[v4 v3], first_page["deploys"].pluck("version")
      assert_not_nil first_page["next_before"]

      get_deploys(limit: 2, before: first_page["next_before"])

      second_page = response.parsed_body
      assert_equal %w[v2 v1], second_page["deploys"].pluck("version")

      get_deploys(limit: 2, before: second_page["next_before"])

      last_page = response.parsed_body
      assert_equal %w[v0], last_page["deploys"].pluck("version")
      assert_nil last_page["next_before"]
    end

    test "the cursor excludes the deploy it points at, so no row is seen twice" do
      3.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (5 - i).minutes.ago.change(usec: 0)) }

      get_deploys(limit: 1)
      cursor = response.parsed_body["next_before"]

      get_deploys(before: cursor)

      assert_equal %w[v1 v0], response.parsed_body["deploys"].pluck("version")
    end

    test "reports no cursor when the last page is not full" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys(limit: 2)

      assert_response :ok
      assert_nil response.parsed_body["next_before"]
      assert_nil response.parsed_body["next_before_id"]
    end

    test "reports no cursor when the last page is exactly full" do
      2.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (5 - i).minutes.ago) }

      get_deploys(limit: 2)

      assert_response :ok
      assert_equal 2, response.parsed_body["deploys"].length
      assert_nil response.parsed_body["next_before"]
    end

    test "pages through deploys sharing a recorded_at without skipping any" do
      shared = 5.minutes.ago.change(usec: 0)
      deploy_event(version: "newest0", status: "post-deploy", recorded_at: 2.minutes.ago.change(usec: 0))
      deploy_event(version: "tie_a00", status: "post-deploy", recorded_at: shared)
      deploy_event(version: "tie_b00", status: "post-deploy", recorded_at: shared)
      deploy_event(version: "oldest0", status: "post-deploy", recorded_at: 9.minutes.ago.change(usec: 0))

      assert_equal %w[newest0 tie_b00 tie_a00 oldest0], paged_versions(limit: 2)
    end

    test "pages across a sub-second boundary without skipping any" do
      base = Time.zone.parse("2026-01-13T13:10:04.978277Z")
      deploy_event(version: "newest0", status: "post-deploy", recorded_at: base + 1.second)
      deploy_event(version: "micro_a", status: "post-deploy", recorded_at: base)
      deploy_event(version: "micro_b", status: "post-deploy", recorded_at: base - Rational(1, 10_000))
      deploy_event(version: "oldest0", status: "post-deploy", recorded_at: base - 1.second)

      assert_equal %w[newest0 micro_a micro_b oldest0], paged_versions(limit: 2)
    end

    test "rejects a cursor id that is not a positive integer" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      ["banana", "-1", "1.5", "0", "00"].each do |before_id|
        get_deploys(before: 1.minute.ago.iso8601(6), before_id: before_id)

        assert_response :bad_request, before_id
        assert_match "before_id", response.parsed_body["error"]
      end
    end

    test "rejects an unparseable cursor rather than serving the newest page again" do
      deploy_event(version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      ["banana", "2026-13-45", "2026-11-28T99:99:99Z"].each do |cursor|
        get_deploys(before: cursor)

        assert_response :bad_request, cursor
        assert_match "ISO 8601", response.parsed_body["error"]
      end
    end

    test "honours a limit, clamps one beyond the page size and ignores a bad one" do
      3.times { |i| deploy_event(version: "v#{i}", status: "post-deploy", recorded_at: (5 - i).minutes.ago) }

      get_deploys(limit: 2)
      assert_equal 2, response.parsed_body["deploys"].length

      [999, 0, "banana"].each do |limit|
        get_deploys(limit: limit)

        assert_response :ok
        assert_equal 3, response.parsed_body["deploys"].length, limit.inspect
      end
    end

    test "excludes other destinations" do
      create(:destination, application: @application, name: "staging")
      create(:deploy, application: @application, destination: "staging", version: "staging1", status: "post-deploy")
      deploy_event(version: "prod1", status: "post-deploy")

      get_deploys

      assert_response :ok
      assert_equal ["prod1"], response.parsed_body["deploys"].pluck("version")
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
      assert_equal ["default1"], response.parsed_body["deploys"].pluck("version")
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

  private

  def deploy_event(**attributes)
    create(:deploy, application: @application, destination: @destination.name, **attributes)
  end

  def paged_versions(limit:)
    seen = []
    cursor = {}

    10.times do
      get_deploys(limit: limit, **cursor)

      assert_response :ok
      body = response.parsed_body
      seen.concat(body["deploys"].pluck("version"))
      break if body["next_before"].blank?

      cursor = {before: body["next_before"], before_id: body["next_before_id"]}
    end

    seen
  end

  def get_deploys(**params)
    get deploys_application_destination_path(@application, @destination.name, format: :json),
      params: params,
      headers: auth_headers(@user.token)
  end
end
