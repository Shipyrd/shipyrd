require "test_helper"
require "helpers/basic_auth_helpers"

class UsersControllerTest < ActionDispatch::IntegrationTest
  setup do
    ENV["COMMUNITY_EDITION"] = "0"
  end

  teardown do
    ENV.delete("COMMUNITY_EDITION")
  end

  describe "unauthenticated" do
    test "should get new" do
      get new_user_url
      assert_response :success
    end

    describe "creating a user" do
      test "should create user without invite link" do
        user = build(:user)

        assert_difference("User.count") do
          post users_url, params: {user: {organization_name: "Initech", email: user.email, name: user.name, password: "secretsecret"}}
        end

        user = User.last

        assert_redirected_to root_url
        assert user
        assert_equal "Initech", user.organizations.last.name
        assert user.organizations.last.admin?(user)
      end

      test "enqueues the Buttondown subscribe with the signup request's IP" do
        user = build(:user)

        post users_url,
          params: {user: {organization_name: "Initech", email: user.email, name: user.name, password: "secretsecret"}},
          headers: {"REMOTE_ADDR" => "203.0.113.42"}

        assert_enqueued_with(job: AddToButtondownJob, args: [User.last.id, {ip_address: "203.0.113.42"}])
      end

      describe "via invite link" do
        setup do
          @organization = create(:organization)
        end

        test "with invalid invite link" do
          user = build(:user)

          assert_no_difference("User.count") do
            post users_url, params: {code: "heyo", user: {email: user.email, name: user.name, password: "secretsecret"}}
          end

          assert_response :unprocessable_content
        end

        test "should create user" do
          invite_link = @organization.invite_links.create!(role: :user)
          user = build(:user)

          assert_no_difference("User.count") do
            post users_url, params: {code: invite_link.code, user: {email: user.email, name: user.name}}
          end

          assert_response :unprocessable_content

          assert_difference("User.count") do
            post users_url, params: {code: invite_link.code, user: {email: user.email, name: user.name, password: "secretsecret"}}
          end

          user = User.last

          assert_redirected_to root_url
          assert user
          assert_equal user.organizations.last, @organization
        end

        test "should create an admin" do
          invite_link = @organization.invite_links.create!(role: :admin)
          user = build(:user)

          assert_difference("User.count") do
            post users_url, params: {code: invite_link.code, user: {email: user.email, name: user.name, password: "secretsecret"}}
          end

          user = User.last

          assert_redirected_to root_url
          assert user.organizations.last.admin?(user)
          assert_equal user.organizations.last, @organization
        end

        test "rolls back user creation when an admin invite link has already been redeemed" do
          invite_link = @organization.invite_links.create!(role: :admin)
          invite_link.accept!(create(:user))

          user = build(:user)

          assert_no_difference("User.count") do
            post users_url, params: {code: invite_link.code, user: {email: user.email, name: user.name, password: "secretsecret"}}
          end

          assert_response :unprocessable_content
          assert_nil User.find_by(email: user.email)
        end
      end
    end
  end

  describe "authenticated" do
    setup do
      @organization = create(:organization)
    end

    describe "admin" do
      setup do
        @admin = create(:user)
        @organization.memberships.create!(user: @admin, role: :admin)
        sign_in(@admin.email, @admin.password)
      end

      test "should get index" do
        get users_url
        assert_response :success
      end

      test "should accept invite" do
        invite_link = @organization.invite_links.create!(role: :admin)

        @new_user = create(:user)
        organization = create(:organization)
        organization.memberships.create!(user: @new_user)

        sign_in(@new_user.email, @new_user.password)

        get new_user_url(code: invite_link.code)
        follow_redirect!

        assert_equal @organization.users.last, @new_user
        assert_equal @organization.id, session[:organization_id]
        assert_match @organization.name, @response.body
      end

      test "should destroy user" do
        @user = create(:user)
        @organization.users << @user

        assert_difference("@organization.users.count", -1) do
          delete user_url(@user)
        end

        assert @user.reload.persisted?
        assert_redirected_to users_url
      end

      test "should only destroy organization users" do
        @other_user = create(:user)
        create(:organization).memberships.create!(user: @other_user)

        assert_no_difference("User.count") do
          delete user_url(@other_user)
        end

        assert_response :not_found
      end
    end

    describe "user" do
      setup do
        @user = create(:user)
        @organization.memberships.create!(user: @user)
        sign_in(@user.email, @user.password)
      end

      test "should not get index" do
        get users_url
        assert_redirected_to root_url
      end

      test "should show user" do
        get user_url(@user)
        assert_response :success
      end

      test "should not destroy user" do
        assert_no_difference("User.count", -1) do
          delete user_url(@user)
        end

        assert_redirected_to root_url
      end

      test "editing someone else's id shows your own settings" do
        other_user = create(:user, name: "Someone else")
        @organization.memberships.create(user: other_user)

        get edit_user_url(other_user)

        assert_response :success
        assert_select "input[name='user[name]'][value=?]", @user.name
        assert_select "input[value=?]", "Someone else", count: 0
      end

      test "updating someone else's id updates only you" do
        other_user = create(:user, name: "Someone else")
        @organization.memberships.create(user: other_user)

        patch user_url(other_user), params: {user: {name: "Renamed"}}

        assert_redirected_to edit_user_url(@user)
        assert_equal "Renamed", @user.reload.name
        assert_equal "Someone else", other_user.reload.name
      end

      test "should get edit for self" do
        get edit_user_url(@user)
        assert_response :success
      end

      test "should update current user" do
        patch user_url(@user), params: {user: {name: "Renamed"}}

        assert_redirected_to edit_user_url(@user)
        assert_equal "Renamed", @user.reload.name
      end

      test "settings show your email but cannot change it" do
        get edit_user_url(@user)

        assert_select "input#user_email[readonly][value=?]", @user.email
        assert_select "input[name='user[email]']", count: 0

        patch user_url(@user), params: {user: {name: "Renamed", email: "new@example.com"}}

        assert_redirected_to edit_user_url(@user)
        assert_equal "Renamed", @user.reload.name
        assert_not_equal "new@example.com", @user.email
      end

      test "settings cannot change your password" do
        patch user_url(@user), params: {user: {password: "anotherpassword"}}

        assert @user.reload.authenticate("secretsecret")
        assert_not @user.authenticate("anotherpassword")
      end

      test "an API token cannot change the email or password" do
        email = @user.email

        patch user_url(@user, format: :json),
          params: {user: {email: "attacker@example.com", password: "attackerpassword"}},
          headers: auth_headers(@user.token)

        @user.reload
        assert_equal email, @user.email
        assert @user.authenticate("secretsecret")
        assert_not @user.authenticate("attackerpassword")
      end

      test "should toggle weekly deploy summary off" do
        assert @user.weekly_deploy_summary?

        patch user_url(@user), params: {user: {weekly_deploy_summary: "0"}}
        assert_redirected_to edit_user_url(@user)

        assert_not @user.reload.weekly_deploy_summary?
      end

      test "settings keep your API token behind a reveal, with copy and rotate" do
        get edit_user_url(@user)

        assert_select "details #user_api_token", text: @user.token
        assert_select "button[data-clipboard-text=?]", @user.token
        assert_select "form[action=?]", api_token_path
      end

      test "settings are never served from Turbo's cache" do
        get edit_user_url(@user)

        assert_select "meta[name='turbo-cache-control'][content='no-cache']"
      end

      test "settings explain how to connect to the MCP server with the token" do
        get edit_user_url(@user)

        assert_select "#mcp" do
          assert_select "#mcp_url", text: "https://mcp.shipyrd.io/mcp"
          assert_select "*", text: /OAuth is not supported/
          assert_select "#mcp_claude_code", text: /Authorization: Bearer <your API token>/
          assert_select "#mcp_json_config", text: /"Authorization": "Bearer <your API token>"/
          assert_select "button[data-clipboard-text*=?]", "Authorization: Bearer #{@user.token}", count: 1
          assert_select "button[data-clipboard-text*=?]", %("Authorization": "Bearer #{@user.token}"), count: 1

          %w[whoami list_applications get_destination lock_destination unlock_destination].each do |tool|
            assert_select "code", text: tool
          end
        end
      end
    end
  end
end
