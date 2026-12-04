require "application_system_test_case"

class UsersTest < ApplicationSystemTestCase
  describe "viewing users" do
    setup do
      @organization = create(:organization)

      @user = create(:user)
      @organization.memberships.create(user: @user)

      @admin = create(:user)
      @organization.memberships.create(user: @admin, role: :admin)

      @other_user = create(:user)
      create(:organization).memberships.create(user: @other_user)

      sign_in_as(@admin.email, @admin.password)
    end

    test "groups" do
      visit users_url

      refute_selector(:xpath, ".//button[@title='#{@other_user.display_name}']")
      assert_selector(:xpath, ".//button[@title='#{@user.display_name}']")
      assert_selector(:xpath, ".//button[@title='#{@admin.display_name}']")
      assert_selector "h4", text: "Users"
      assert_selector "h4", text: "Admins"
    end
  end

  describe "API token" do
    setup do
      @user = create(:user)
      create(:organization).memberships.create!(user: @user)

      sign_in_as(@user.email, @user.password)
    end

    test "rotating it" do
      old_token = @user.token

      visit edit_user_url(@user)
      assert_no_text old_token

      find("summary", text: "Show token").click
      assert_selector "#user_api_token", text: old_token

      accept_confirm do
        click_on "Rotate token"
      end

      assert_text "API token rotated"
      find("summary", text: "Show token").click
      assert_selector "#user_api_token", text: @user.reload.token
      assert_no_text old_token
    end

    test "copying it" do
      visit edit_user_url(@user)

      click_on "Copy token"

      assert_selector "button.clipboard", text: "Copied!"
    end
  end

  describe "signup" do
    test "creating a user" do
      @user = build(:user)

      visit new_user_url

      assert_link "Sign in", href: new_session_path

      fill_in "Name", with: @user.name
      fill_in "Organization name", with: "Initech"
      fill_in "Email", with: @user.email
      fill_in "Password", with: "secretsecret"

      click_on "Create account"

      assert_text "Welcome to Shipyrd"
    end
  end

  describe "invite links" do
    setup do
      @organization = create(:organization)
      @user = build(:user)
    end

    test "creating via user invite link" do
      code = InviteLink.create!(role: :user, organization: @organization).code

      visit new_user_url(code: code)

      assert_no_field "Organization name"

      fill_in "Name", with: @user.name
      fill_in "Email", with: @user.email
      fill_in "Password", with: "secretsecret"

      click_on "Create account"

      assert_text "Welcome to Shipyrd"

      visit users_url
      assert_text "Welcome to Shipyrd"
    end

    test "creating via admin invite link" do
      code = InviteLink.create!(role: :admin, organization: @organization).code

      visit new_user_url(code: code)

      fill_in "Name", with: @user.name
      fill_in "Email", with: @user.email
      fill_in "Password", with: "secretsecret"

      click_on "Create account"

      assert_text "Welcome to Shipyrd"

      visit users_url
      assert_text "Invite a user to #{@organization.name}"
    end
  end
end
