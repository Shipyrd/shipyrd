require "test_helper"
require "helpers/basic_auth_helpers"

class ForgeryProtectionTest < ActionDispatch::IntegrationTest
  setup do
    @user = create(:user)
    @organization = create(:organization)
    @organization.memberships.create!(user: @user)
    @application = create(:application, organization: @organization, name: "Shipyrd Web")
    @production = @application.destinations.create!(name: "production")
  end

  test "a session request asking for JSON still needs an authenticity token" do
    sign_in(@user.email, @user.password)

    with_forgery_protection do
      put lock_application_destination_path(@application.slug, "production"), headers: {Accept: "application/json"}
    end

    assert_response :unprocessable_content
    assert_not @production.reload.locked?
  end

  test "a session request with a .json extension still needs an authenticity token" do
    sign_in(@user.email, @user.password)

    with_forgery_protection do
      put lock_application_destination_path(@application.slug, "production", format: :json)
    end

    assert_response :unprocessable_content
    assert_not @production.reload.locked?
  end

  test "a session request asking for JSON alongside HTML still needs an authenticity token" do
    sign_in(@user.email, @user.password)

    with_forgery_protection do
      patch user_url(@user), params: {user: {name: "Forged"}}, headers: {Accept: "application/json, text/html"}
    end

    assert_response :unprocessable_content
    assert_not_equal "Forged", @user.reload.name
  end

  test "a request authenticated with a user token needs no authenticity token" do
    with_forgery_protection do
      put lock_application_destination_path(@application.slug, "production"),
        headers: {Accept: "application/json", **auth_headers(@user.token)}
    end

    assert_response :ok
    assert_equal @user, @production.reload.locker
  end

  test "a deploy authenticated with an application token needs no authenticity token" do
    with_forgery_protection do
      post deploys_url(format: :json),
        params: {deploy: {command: "deploy", status: "pre-deploy", performer: "nick", version: "123456", service_version: "web@123456", recorded_at: Time.zone.now}},
        headers: auth_headers(@application.token)
    end

    assert_response :created
  end

  test "incoming webhooks need no authenticity token" do
    webhook = @application.incoming_webhooks.create!(provider: :honeybadger, token: SecureRandom.hex(32))

    with_forgery_protection do
      post incoming_honeybadger_url(webhook.token),
        params: {event: :deployed, deploy: {environment: "production", revision: "1234567abcd", local_username: "nick", created_at: Time.zone.now}}
    end

    assert_response :created
  end

  private

  def with_forgery_protection
    original = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    yield
  ensure
    ActionController::Base.allow_forgery_protection = original
  end
end
