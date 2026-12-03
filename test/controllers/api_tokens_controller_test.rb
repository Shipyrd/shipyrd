require "test_helper"
require "helpers/basic_auth_helpers"

class ApiTokensControllerTest < ActionDispatch::IntegrationTest
  setup do
    @user = create(:user)
    create(:organization).memberships.create!(user: @user)
  end

  test "rotating replaces the token and retires the old one" do
    old_token = @user.token
    sign_in(@user.email, @user.password)

    patch api_token_url

    assert_redirected_to edit_user_url(@user)
    assert_equal "API token rotated. Anything using the old token will stop working.", flash[:notice]
    assert_not_equal old_token, @user.reload.token

    get me_url, headers: {Accept: "application/json", **auth_headers(old_token)}
    assert_response :unauthorized

    get me_url, headers: {Accept: "application/json", **auth_headers(@user.token)}
    assert_response :ok
  end

  test "requires signing in" do
    assert_no_changes -> { @user.reload.token } do
      patch api_token_url
    end

    assert_redirected_to new_session_url
  end

  test "cannot be done with the token itself" do
    assert_no_changes -> { @user.reload.token } do
      patch api_token_url, headers: auth_headers(@user.token)
    end

    assert_response :forbidden
  end

  test "cannot be done with the token itself, as JSON" do
    assert_no_changes -> { @user.reload.token } do
      patch api_token_url, headers: {Accept: "application/json", **auth_headers(@user.token)}
    end

    assert_response :forbidden
  end

  test "is not available as JSON, where forgery protection is off" do
    sign_in(@user.email, @user.password)

    assert_no_changes -> { @user.reload.token } do
      patch api_token_url(format: :json)
    end

    assert_response :not_acceptable
  end
end
