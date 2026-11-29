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
  describe "deploy history via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "returns one entry per version, newest first" do
      create(:deploy, application: @application, destination: @destination.name, version: "aaa111", status: "pre-deploy", recorded_at: 3.minutes.ago)
      create(:deploy, application: @application, destination: @destination.name, version: "aaa111", status: "post-deploy", recorded_at: 2.minutes.ago, runtime: 42)
      create(:deploy, application: @application, destination: @destination.name, version: "bbb222", status: "post-deploy", recorded_at: 1.minute.ago, commit_message: "Latest work")

      get deploys_application_destination_path(@application, @destination.name, format: :json),
        headers: auth_headers(@user.token)

      assert_response :ok

      body = response.parsed_body
      assert_equal @application.slug, body.dig("application", "slug")
      assert_equal "production", body["destination"]
      assert_equal %w[bbb222 aaa111], body["deploys"].pluck("version")

      assert_equal "post-deploy", body["deploys"].last["status"]
      assert_equal 42, body["deploys"].last["runtime"]
      assert_equal "Latest work", body["deploys"].first["commit_message"]
    end

    test "reports a redeployed version as a separate entry" do
      create(:deploy, application: @application, destination: @destination.name, version: "aaa111", status: "post-deploy", recorded_at: 3.minutes.ago)
      create(:deploy, application: @application, destination: @destination.name, version: "bbb222", status: "post-deploy", recorded_at: 2.minutes.ago)
      create(:deploy, application: @application, destination: @destination.name, version: "aaa111", status: "post-deploy", recorded_at: 1.minute.ago)

      get deploys_application_destination_path(@application, @destination.name, format: :json),
        headers: auth_headers(@user.token)

      assert_response :ok
      assert_equal %w[aaa111 bbb222 aaa111], response.parsed_body["deploys"].pluck("version")
    end

    test "honours a limit" do
      3.times { |i| create(:deploy, application: @application, destination: @destination.name, version: "v#{i}", recorded_at: i.minutes.ago) }

      get deploys_application_destination_path(@application, @destination.name, format: :json),
        params: {limit: 2},
        headers: auth_headers(@user.token)

      assert_response :ok
      assert_equal 2, response.parsed_body["deploys"].length
    end

    test "clamps a limit beyond the page size and ignores a bad one" do
      create(:deploy, application: @application, destination: @destination.name, version: "aaa111")

      [999, 0, "banana"].each do |limit|
        get deploys_application_destination_path(@application, @destination.name, format: :json),
          params: {limit: limit},
          headers: auth_headers(@user.token)

        assert_response :ok
        assert_equal 1, response.parsed_body["deploys"].length
      end
    end

    test "excludes other destinations" do
      create(:destination, application: @application, name: "staging")
      create(:deploy, application: @application, destination: "staging", version: "staging1")
      create(:deploy, application: @application, destination: @destination.name, version: "prod1")

      get deploys_application_destination_path(@application, @destination.name, format: :json),
        headers: auth_headers(@user.token)

      assert_response :ok
      assert_equal ["prod1"], response.parsed_body["deploys"].pluck("version")
    end

    test "404s for another organization's application" do
      other = create(:destination, name: "production")

      get deploys_application_destination_path(other.application, "production", format: :json),
        headers: auth_headers(@user.token)

      assert_response :not_found
    end
  end

  describe "commit lookup via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "returns only the runs of a matching commit, matched as a prefix" do
      deploy_event(version: "9f2c1ab3d4e5f60718293a4b5c6d7e8f90a1b2c3", status: "post-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "bbb2229999", status: "post-deploy", recorded_at: 2.minutes.ago)

      get_deploys(commit: "9f2c1ab")

      assert_response :ok
      assert_equal ["9f2c1ab3d4e5f60718293a4b5c6d7e8f90a1b2c3"], response.parsed_body["deploys"].pluck("version")
      assert_equal "9f2c1ab", response.parsed_body["commit"]
    end

    test "a commit that never shipped here returns no deploys" do
      deploy_event(version: "bbb2229999", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys(commit: "9f2c1ab")

      assert_response :ok
      assert_empty response.parsed_body["deploys"]
    end

    test "keeps two runs of one commit separated by another commit apart" do
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: 6.minutes.ago)
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 5.minutes.ago)
      deploy_event(version: "bbb2229999", status: "post-deploy", recorded_at: 4.minutes.ago)
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 2.minutes.ago)

      get_deploys(commit: "aaa1119999", events: true)

      assert_response :ok

      runs = response.parsed_body["deploys"]
      assert_equal %w[aaa1119999 aaa1119999], runs.pluck("version")
      assert_equal [2, 2], runs.pluck("events").map(&:length)
    end

    test "finds a commit older than the scanned window" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 60.minutes.ago)
      15.times do |i|
        deploy_event(version: "bbb222999#{i}", status: "post-deploy", recorded_at: (50 - i).minutes.ago)
      end

      get_deploys(commit: "aaa1119999", limit: 1)

      assert_response :ok
      assert_equal ["aaa1119999"], response.parsed_body["deploys"].pluck("version")
    end

    test "matches a commit whatever its case, and echoes it lowercased" do
      deploy_event(version: "AAA1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys(commit: "  AAA1119")

      assert_response :ok
      assert_equal ["AAA1119999"], response.parsed_body["deploys"].pluck("version")
      assert_equal "aaa1119", response.parsed_body["commit"]
    end

    test "rejects a malformed commit rather than ignoring it" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      ["abc", "banana7", "aaa111%", "aaa111_", "aaa111#{"9" * 60}"].each do |commit|
        get_deploys(commit: commit)

        assert_response :bad_request, commit
        assert_match "hexadecimal", response.parsed_body["error"]
      end
    end

    test "excludes a matching commit deployed to another destination" do
      create(:destination, application: @application, name: "staging")
      create(:deploy, application: @application, destination: "staging", version: "aaa1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys(commit: "aaa1119999")

      assert_response :ok
      assert_empty response.parsed_body["deploys"]
    end

    test "reports no filter when none was given" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys

      assert_response :ok
      assert_nil response.parsed_body["commit"]
    end
  end

  describe "deploy run state via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "a run ending in post-deploy succeeded, and keeps its raw status" do
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 2.minutes.ago)

      get_deploys

      run = response.parsed_body["deploys"].first
      assert_equal "succeeded", run["state"]
      assert_equal "post-deploy", run["status"]
    end

    test "a run ending in failed failed, even after an earlier post-deploy" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa1119999", status: "failed", recorded_at: 2.minutes.ago)

      get_deploys

      assert_equal "failed", response.parsed_body["deploys"].first["state"]
    end

    test "the newest unfinished run is in progress" do
      deploy_event(version: "aaa1119999", status: "pre-build", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: 2.minutes.ago)

      get_deploys

      assert_equal "in_progress", response.parsed_body["deploys"].first["state"]
    end

    test "an unfinished run superseded by a newer one is stalled" do
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "bbb2229999", status: "pre-deploy", recorded_at: 2.minutes.ago)

      get_deploys

      runs = response.parsed_body["deploys"]
      assert_equal %w[in_progress stalled], runs.pluck("state")
    end

    test "a finished run stays succeeded once superseded" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 3.minutes.ago)
      deploy_event(version: "bbb2229999", status: "pre-deploy", recorded_at: 2.minutes.ago)

      get_deploys

      assert_equal %w[in_progress succeeded], response.parsed_body["deploys"].pluck("state")
    end

    test "the newest unfinished run is stalled once it goes quiet" do
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: 31.minutes.ago)

      get_deploys

      assert_equal "stalled", response.parsed_body["deploys"].first["state"]
    end

    test "reports when a run started, finished and how long it took" do
      started = 5.minutes.ago.change(usec: 0)
      deploy_event(version: "aaa1119999", status: "pre-deploy", recorded_at: started)
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: started + 90.seconds, runtime: 42)

      get_deploys

      run = response.parsed_body["deploys"].first
      assert_equal started.iso8601(3), Time.zone.parse(run["started_at"]).iso8601(3)
      assert_equal (started + 90.seconds).iso8601(3), Time.zone.parse(run["finished_at"]).iso8601(3)
      assert_equal 90, run["duration_seconds"]
      assert_equal 42, run["runtime"]
    end

    test "a single-event run took no measurable time" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys

      assert_equal 0, response.parsed_body["deploys"].first["duration_seconds"]
    end
  end

  describe "deploy lifecycle events via API" do
    setup do
      @user = create(:user)
      @organization.memberships.create(user: @user)
    end

    test "omits the hook events unless they are asked for" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      get_deploys

      assert_not response.parsed_body["deploys"].first.key?("events")
    end

    test "returns the hook events oldest first when asked for" do
      deploy_event(version: "aaa1119999", status: "pre-connect", recorded_at: 4.minutes.ago, role: "web")
      deploy_event(version: "aaa1119999", status: "pre-build", recorded_at: 3.minutes.ago)
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 2.minutes.ago, runtime: 42)

      get_deploys(events: true)

      events = response.parsed_body["deploys"].first["events"]
      assert_equal %w[pre-connect pre-build post-deploy], events.pluck("status")
      assert_equal "web", events.first["role"]
      assert_equal 42, events.last["runtime"]
    end

    test "keeps a run longer than the scanned window rather than dropping it" do
      12.times { |i| deploy_event(version: "aaa1119999", status: "pre-build", recorded_at: (20 - i).minutes.ago) }

      get_deploys(limit: 1)

      assert_response :ok
      assert_equal ["aaa1119999"], response.parsed_body["deploys"].pluck("version")
    end

    test "drops the oldest run when the scanned window filled, so no run reports a truncated start" do
      15.times { |i| deploy_event(version: "bbb2229999", status: "pre-build", recorded_at: (40 - i).minutes.ago) }
      10.times { |i| deploy_event(version: "aaa1119999", status: "pre-build", recorded_at: (20 - i).minutes.ago) }

      get_deploys(limit: 2)

      assert_response :ok
      assert_equal ["aaa1119999"], response.parsed_body["deploys"].pluck("version")
    end

    test "treats a falsy events param as off" do
      deploy_event(version: "aaa1119999", status: "post-deploy", recorded_at: 1.minute.ago)

      ["0", "false", "off", ""].each do |events|
        get_deploys(events: events)

        assert_not response.parsed_body["deploys"].first.key?("events"), events.inspect
      end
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

  def get_deploys(**params)
    get deploys_application_destination_path(@application, @destination.name, format: :json),
      params: params,
      headers: auth_headers(@user.token)
  end
end
