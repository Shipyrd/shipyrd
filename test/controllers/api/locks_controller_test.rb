require "test_helper"
require "helpers/basic_auth_helpers"

class Api::LocksControllerTest < ActionDispatch::IntegrationTest
  setup do
    ENV["COMMUNITY_EDITION"] = "0"

    @ada = create(:user)
    @grace = create(:user)
    @organization = create(:organization, :subscribed, name: "Acme")
    [@ada, @grace].each { |user| @organization.memberships.create(user: user) }

    @application = create(:application, organization: @organization, name: "Shipyrd Web")
    @production = @application.destinations.create!(name: "production")
  end

  teardown do
    ENV.delete("COMMUNITY_EDITION")
  end

  test "locks a free destination as the token's user" do
    lock "shipyrd-web", "production", as: @ada

    assert_response :ok
    assert response.parsed_body["locked"]
    assert_equal @ada.display_name, response.parsed_body["locked_by"]
    assert_equal @ada, @production.reload.locker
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

  test "refuses to take over someone else's lock, and names them" do
    @production.lock!(@grace)

    lock "shipyrd-web", "production", as: @ada

    assert_response :conflict
    body = response.parsed_body
    assert_equal "lock_held", body["code"]
    assert_equal @grace.display_name, body["locked_by"]
    assert body["locked_at"].present?
    assert_match "already locked by #{@grace.display_name}", body["error"]
    assert_equal @grace, @production.reload.locker
  end

  test "unlocks your own lock" do
    @production.lock!(@ada)

    unlock "shipyrd-web", "production", as: @ada

    assert_response :ok
    assert_not response.parsed_body["locked"]
    assert_not @production.reload.locked?
  end

  test "unlocking a free destination changes nothing and does not notify" do
    Destination.any_instance.expects(:dispatch_notifications).never

    unlock "shipyrd-web", "production", as: @ada

    assert_response :ok
    assert_not response.parsed_body["locked"]
  end

  test "refuses to remove someone else's lock" do
    @production.lock!(@grace)

    unlock "shipyrd-web", "production", as: @ada

    assert_response :conflict
    assert_equal "lock_held", response.parsed_body["code"]
    assert_equal @grace, @production.reload.locker
  end

  test "default names the destination with a blank name" do
    blank = @application.destinations.create!(name: nil)

    lock "shipyrd-web", "default", as: @ada

    assert_response :ok
    assert_equal "default", response.parsed_body["display_name"]
    assert blank.reload.locked?
    assert_not @production.reload.locked?
  end

  test "a destination name with a dot is a name, not a format" do
    eu = @application.destinations.create!(name: "eu.production")

    lock "shipyrd-web", "eu.production", as: @ada

    assert_response :ok
    assert eu.reload.locked?
  end

  test "an unknown destination is a 404 listing the ones that exist" do
    lock "shipyrd-web", "staging", as: @ada

    assert_response :not_found
    assert_equal "destination_not_found", response.parsed_body["code"]
    assert_equal ["production"], response.parsed_body["destinations"]
  end

  test "an unknown application is a 404" do
    lock "nope", "production", as: @ada

    assert_response :not_found
    assert_equal "application_not_found", response.parsed_body["code"]
  end

  test "an application in an organization you do not belong to is a 404" do
    stranger = create(:user)
    create(:organization, :subscribed).memberships.create(user: stranger)

    lock "shipyrd-web", "production", as: stranger

    assert_response :not_found
    assert_not @production.reload.locked?
  end

  test "a slug in two of your organizations is refused until organization_id picks one" do
    other = create(:organization, :subscribed, name: "Side project")
    other.memberships.create(user: @ada)
    twin = create(:application, organization: other, name: "Shipyrd Web")
    twin_production = twin.destinations.create!(name: "production")

    lock "shipyrd-web", "production", as: @ada

    assert_response :unprocessable_content
    body = response.parsed_body
    assert_equal "ambiguous_application", body["code"]
    assert_equal ["Acme", "Side project"], body["organizations"].pluck("name")
    assert_not @production.reload.locked?
    assert_not twin_production.reload.locked?

    lock "shipyrd-web", "production", as: @ada, organization_id: other.id

    assert_response :ok
    assert twin_production.reload.locked?
    assert_not @production.reload.locked?
  end

  test "organization_id for an organization you do not belong to is a 404" do
    lock "shipyrd-web", "production", as: @ada, organization_id: create(:organization).id

    assert_response :not_found
  end

  test "the application's own organization must be subscribed, not just any of yours" do
    unpaid = create(:organization, name: "Unpaid")
    unpaid.memberships.create(user: @ada)
    unpaid_app = create(:application, organization: unpaid, name: "Hobby")
    unpaid_app.destinations.create!(name: "production")

    lock "hobby", "production", as: @ada

    assert_response :payment_required
    assert_match "/billing/checkout", response.parsed_body["billing_url"]
  end

  test "community edition does not require a subscription" do
    ENV["COMMUNITY_EDITION"] = "1"
    @organization.update!(stripe_subscription_status: "canceled")

    lock "shipyrd-web", "production", as: @ada

    assert_response :ok
  end

  test "requires a user token" do
    put api_destination_lock_url("shipyrd-web", "production")
    assert_response :unauthorized

    put api_destination_lock_url("shipyrd-web", "production"), headers: auth_headers(@application.token)
    assert_response :unauthorized
    assert_not @production.reload.locked?
  end

  private

  def lock(application, destination, as:, **params)
    put api_destination_lock_url(application, destination), params: params, headers: auth_headers(as.token)
  end

  def unlock(application, destination, as:, **params)
    delete api_destination_lock_url(application, destination), params: params, headers: auth_headers(as.token)
  end
end
