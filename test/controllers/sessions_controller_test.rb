require "test_helper"
require "helpers/basic_auth_helpers"

class SessionsControllerTest < ActionDispatch::IntegrationTest
  test "should get new" do
    get new_session_url
    assert_response :success
  end

  describe "with user" do
    setup do
      @user = create(:user)
    end

    test "with invalid credentials" do
      post session_url, params: {email: @user.email, password: "nah"}

      assert_redirected_to new_session_url
    end

    test "with valid credentials" do
      post session_url, params: {email: @user.email, password: @user.password}

      assert_redirected_to root_path
    end

    test "without a password field" do
      post session_url, params: {email: @user.email}

      assert_redirected_to new_session_url
      assert_nil session[:user_id]
    end

    test "without an email field" do
      post session_url, params: {password: @user.password}

      assert_redirected_to new_session_url
      assert_nil session[:user_id]
    end

    test "with a blank password" do
      post session_url, params: {email: @user.email, password: ""}

      assert_redirected_to new_session_url
      assert_nil session[:user_id]
    end

    test "with a blank password for a user who has no password" do
      user = create(:user, password: nil)

      assert_nil user.password_digest

      post session_url, params: {email: user.email, password: ""}

      assert_redirected_to new_session_url
      assert_nil session[:user_id]
    end

    test "with valid credentials sets organization_id in session" do
      organization = create(:organization)
      create(:membership, user: @user, organization: organization)

      post session_url, params: {email: @user.email, password: @user.password}

      assert_equal organization.id, session[:organization_id]
    end

    test "sign out" do
      post session_url, params: {email: @user.email, password: @user.password}
      delete session_url

      assert_redirected_to new_session_url
    end
  end
end
