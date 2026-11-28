# frozen_string_literal: true

require "test_helper"
require "helpers/basic_auth_helpers"

# ApplicationController allows 60 requests a minute. These pin who a request counts
# against: the holder of a valid token, otherwise the address.
class RateLimitTest < ActionDispatch::IntegrationTest
  LIMIT = 60

  setup do
    ENV["COMMUNITY_EDITION"] = "1"

    # The test cache is a null store, so nothing is ever counted. rate_limit binds
    # its store when the class loads, so route that store's counting to a real one
    # for the length of the test instead.
    @store = ApplicationController.cache_store
    counter = ActiveSupport::Cache::MemoryStore.new
    @store.define_singleton_method(:increment) { |*args, **options| counter.increment(*args, **options) }

    @organization = create(:organization)
    @ada = create(:user)
    @grace = create(:user)
    [@ada, @grace].each { |user| @organization.memberships.create(user: user) }
  end

  teardown do
    @store.singleton_class.remove_method(:increment)
    ENV.delete("COMMUNITY_EDITION")
  end

  # The hosted MCP server sends every user from one address.
  test "each token holder gets their own allowance, even from one address" do
    LIMIT.times { get me_url, headers: json_headers(@ada.token) }
    assert_response :ok

    get me_url, headers: json_headers(@ada.token)
    assert_response :too_many_requests

    get me_url, headers: json_headers(@grace.token)
    assert_response :ok
  end

  test "invalid tokens count against the address, so inventing them buys nothing" do
    LIMIT.times { |i| get me_url, headers: json_headers("invented-#{i}") }
    assert_response :unauthorized

    get me_url, headers: json_headers("invented-again")
    assert_response :too_many_requests
  end

  test "a valid token is not held back by an address that is over its limit" do
    LIMIT.times { |i| get me_url, headers: json_headers("invented-#{i}") }

    get me_url, headers: json_headers(@ada.token)
    assert_response :ok
  end

  test "an application token counts against its application" do
    application = create(:application, organization: @organization)
    payload = {deploy: {command: "deploy", status: "pre-connect", performer: "ada"}}

    LIMIT.times { post deploys_url, params: payload, headers: auth_headers(application.token), as: :json }

    post deploys_url, params: payload, headers: auth_headers(application.token), as: :json
    assert_response :too_many_requests

    get me_url, headers: json_headers(@ada.token)
    assert_response :ok
  end

  private

  def json_headers(token)
    {Accept: "application/json", **auth_headers(token)}
  end
end
