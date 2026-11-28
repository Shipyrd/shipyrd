# frozen_string_literal: true

require "test_helper"
require "helpers/basic_auth_helpers"

# GET /me as JSON: who a token belongs to. The hosted MCP server calls it at
# connect. It is users#edit, which already requires the user to be themselves.
class UsersMeTest < ActionDispatch::IntegrationTest
  setup do
    ENV["COMMUNITY_EDITION"] = "0"

    @user = create(:user)
    @organization = create(:organization, :subscribed, name: "Acme")
    @organization.memberships.create(user: @user, role: :admin)
  end

  teardown do
    ENV.delete("COMMUNITY_EDITION")
  end

  test "returns the user and their organizations" do
    get me_url, headers: json_headers(@user.token)

    assert_response :ok

    body = response.parsed_body
    assert_equal @user.id, body.dig("user", "id")
    assert_equal @user.email, body.dig("user", "email")
    assert_equal ["Acme"], body["organizations"].pluck("name")
    assert body["organizations"].first["active_subscription"]
    assert body["organizations"].first["admin"]
  end

  test "requires a token" do
    get me_url, headers: {Accept: "application/json"}

    assert_response :unauthorized
    assert_equal "Authorization token required", response.parsed_body["error"]
  end

  test "rejects an invalid token" do
    get me_url, headers: json_headers("nope")

    assert_response :unauthorized
    assert_equal "Invalid token", response.parsed_body["error"]
  end

  test "rejects an application token" do
    application = create(:application, organization: @organization)

    get me_url, headers: json_headers(application.token)

    assert_response :unauthorized
  end

  # The API is not gated on billing; clients that are, like the hosted MCP
  # server, read active_subscription and billing_url from here.
  test "answers without a subscription, saying so and where to subscribe" do
    user = create(:user)
    create(:organization, name: "Unpaid").memberships.create(user: user)

    get me_url, headers: json_headers(user.token)

    assert_response :ok

    body = response.parsed_body
    assert_equal [false], body["organizations"].pluck("active_subscription")
    assert_match "/billing/checkout", body["billing_url"]
  end

  test "a trial is not an active subscription" do
    user = create(:user)
    organization = create(:organization)
    organization.memberships.create(user: user)

    assert organization.trial_active?

    get me_url, headers: json_headers(user.token)

    assert_response :ok
    assert_equal [false], response.parsed_body["organizations"].pluck("active_subscription")
  end

  test "reports each organization's subscription" do
    @organization.memberships.find_by(user: @user).destroy
    create(:organization, name: "Unpaid").memberships.create(user: @user)
    create(:organization, :subscribed, name: "Paid").memberships.create(user: @user)

    get me_url, headers: json_headers(@user.token)

    assert_response :ok

    subscribed = response.parsed_body["organizations"].to_h { |o| [o["name"], o["active_subscription"]] }
    assert_equal({"Paid" => true, "Unpaid" => false}, subscribed)
  end

  test "as a page, it is your own settings" do
    sign_in(@user.email, @user.password)

    get me_url

    assert_response :success
    assert_select "form[action=?]", user_path(@user)
  end

  test "does not leak the token" do
    get me_url, headers: json_headers(@user.token)

    assert_not_includes response.body, @user.token
  end

  private

  def json_headers(token)
    {Accept: "application/json", **auth_headers(token)}
  end
end
