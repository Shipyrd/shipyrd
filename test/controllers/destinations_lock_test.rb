require "test_helper"
require "helpers/basic_auth_helpers"

# Locking and unlocking through DestinationsController: the dashboard, and the
# JSON API the hosted MCP server uses through shipyrd-gem's Shipyrd::Destination.
class DestinationsLockTest < ActionDispatch::IntegrationTest
  setup do
    @ada = create(:user)
    @grace = create(:user)
    @organization = create(:organization, name: "Acme")
    [@ada, @grace].each { |user| @organization.memberships.create(user: user) }

    @application = create(:application, organization: @organization, name: "Shipyrd Web")
    @production = @application.destinations.create!(name: "production")
  end

  test "locks a free destination as the token's user, by application slug" do
    lock "shipyrd-web", "production", as: @ada

    assert_response :ok
    assert response.parsed_body["locked"]
    assert_equal @ada.display_name, response.parsed_body["locked_by"]
    assert_equal @ada, @production.reload.locker
  end

  test "the application id still works" do
    lock @application.id, "production", as: @ada

    assert_response :ok
    assert @production.reload.locked?
  end

  test "refuses to lock a destination someone else holds, and names them" do
    @production.lock!(@grace)

    Destination.any_instance.expects(:dispatch_notifications).never
    lock "shipyrd-web", "production", as: @ada

    assert_response :conflict
    body = response.parsed_body
    assert_equal "lock_held", body["code"]
    assert_equal @grace.display_name, body["locked_by"]
    assert body["locked_at"].present?
    assert_match "already locked by #{@grace.display_name}", body["error"]
    assert_equal @grace, @production.reload.locker
  end

  test "locking your own lock again changes nothing and does not notify again" do
    @production.lock!(@ada)
    locked_at = @production.reload.locked_at

    Destination.any_instance.expects(:dispatch_notifications).never
    travel 1.minute do
      lock "shipyrd-web", "production", as: @ada
    end

    assert_response :ok
    assert_equal locked_at, @production.reload.locked_at
  end

  test "anyone can unlock someone else's lock" do
    @production.lock!(@grace)

    unlock "shipyrd-web", "production", as: @ada

    assert_response :ok
    assert_not response.parsed_body["locked"]
    assert_not @production.reload.locked?
  end

  test "unlocking a free destination changes nothing and does not notify" do
    Destination.any_instance.expects(:dispatch_notifications).never

    unlock "shipyrd-web", "production", as: @ada

    assert_response :ok
  end

  test "default names the destination with a blank name" do
    blank = @application.destinations.create!(name: nil)

    lock "shipyrd-web", "default", as: @ada

    assert_response :ok
    assert blank.reload.locked?
    assert_not @production.reload.locked?
  end

  test "an unknown destination is the same 404 as before, plus a code and the real ones" do
    @application.destinations.create!(name: "staging")

    lock "shipyrd-web", "qa", as: @ada

    assert_response :not_found
    body = response.parsed_body
    assert_equal "Not found", body["error"]
    assert_equal "destination_not_found", body["code"]
    assert_equal ["production", "staging"], body["destinations"]
  end

  test "a dotted destination name works when the dot is sent as %2E" do
    eu = @application.destinations.create!(name: "eu.production")

    # The raw path, as shipyrd-gem sends it: a path helper would escape the "%".
    put "/applications/shipyrd-web/destinations/eu%2Eproduction/lock",
      headers: {Accept: "application/json", **auth_headers(@ada.token)}

    assert_response :ok
    assert eu.reload.locked?
  end

  # An existing caller using ids must never be redirected to an application
  # whose slug happens to be that number.
  test "an all-digits identifier is the id before it is a slug" do
    numbered = create(:application, organization: @organization, name: "Numbered", slug: @application.id.to_s)
    numbered_production = numbered.destinations.create!(name: "production")

    lock @application.id.to_s, "production", as: @ada

    assert_response :ok
    assert @production.reload.locked?
    assert_not numbered_production.reload.locked?
  end

  test "an all-digits slug with no such id still finds the slug" do
    numbered = create(:application, organization: @organization, name: "Year", slug: "2024")
    year_production = numbered.destinations.create!(name: "production")

    lock "2024", "production", as: @ada

    assert_response :ok
    assert year_production.reload.locked?
  end

  test "a slug starting with an id is not read as that id" do
    lock "#{@application.id}-missing", "production", as: @ada

    assert_response :not_found
    assert_equal "application_not_found", response.parsed_body["code"]
    assert_not @production.reload.locked?
  end

  test "an unknown application is a 404" do
    lock "nope", "production", as: @ada

    assert_response :not_found
    assert_equal "application_not_found", response.parsed_body["code"]
  end

  test "an application in an organization you do not belong to is a 404, by slug or id" do
    stranger = create(:user)
    create(:organization).memberships.create(user: stranger)

    lock "shipyrd-web", "production", as: stranger
    assert_response :not_found

    lock @application.id, "production", as: stranger
    assert_response :not_found

    assert_not @production.reload.locked?
  end

  test "reaches an application in any of your organizations, not just the first" do
    other = create(:organization, name: "Side project")
    other.memberships.create(user: @ada)
    hobby = create(:application, organization: other, name: "Hobby")
    hobby_production = hobby.destinations.create!(name: "production")

    lock "hobby", "production", as: @ada

    assert_response :ok
    assert hobby_production.reload.locked?
  end

  test "a slug in two of your organizations is refused until organization_id picks one" do
    other = create(:organization, name: "Side project")
    other.memberships.create(user: @ada)
    twin = create(:application, organization: other, name: "Shipyrd Web")
    twin_production = twin.destinations.create!(name: "production")
    # Ada's third organization has no application by that slug, so it is no use
    # as an organization_id and is not listed.
    create(:organization, name: "Unrelated").memberships.create(user: @ada)

    lock "shipyrd-web", "production", as: @ada

    assert_response :unprocessable_content
    body = response.parsed_body
    assert_equal "ambiguous_application", body["code"]
    assert_equal ["Acme", "Side project"], body["organizations"].pluck("name")
    assert_not @production.reload.locked?

    lock "shipyrd-web", "production", as: @ada, organization_id: other.id

    assert_response :ok
    assert twin_production.reload.locked?
    assert_not @production.reload.locked?
  end

  test "works without a subscription" do
    assert_not @organization.active_subscription?

    lock "shipyrd-web", "production", as: @ada

    assert_response :ok
  end

  test "requires a user token" do
    put lock_application_destination_path("shipyrd-web", "production"), headers: {Accept: "application/json", **auth_headers(@application.token)}

    assert_response :unauthorized
    assert_not @production.reload.locked?
  end

  describe "the dashboard" do
    setup do
      sign_in(@ada.email, @ada.password)
    end

    test "locks by id and redirects" do
      patch lock_application_destination_path(@application, @production)

      assert_redirected_to root_path
      assert_equal @ada, @production.reload.locker
    end

    test "refuses someone else's lock with an alert" do
      @production.lock!(@grace)

      patch lock_application_destination_path(@application, @production)

      assert_redirected_to root_path
      assert_match "already locked by #{@grace.display_name}", flash[:alert]
      assert_equal @grace, @production.reload.locker
    end

    test "unlocks someone else's lock" do
      @production.lock!(@grace)

      delete unlock_application_destination_path(@application, @production)

      assert_redirected_to root_path
      assert_not @production.reload.locked?
    end
  end

  private

  def lock(application, destination, as:, **params)
    put lock_application_destination_path(application, destination),
      params: params, headers: {Accept: "application/json", **auth_headers(as.token)}
  end

  def unlock(application, destination, as:, **params)
    delete unlock_application_destination_path(application, destination),
      params: params, headers: {Accept: "application/json", **auth_headers(as.token)}
  end
end
