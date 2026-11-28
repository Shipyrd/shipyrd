# frozen_string_literal: true

require "test_helper"

class UserTest < ActiveSupport::TestCase
  it "creates an email record" do
    user = create(:user, email: "hello@world.com")

    assert "hello@world.com", user.email_addresses.first.email
  end

  it "deletes user oauth tokens" do
    user = create(:user)
    user.oauth_tokens.create!

    assert_difference("user.oauth_tokens.count", -1) do
      user.destroy
    end
  end

  it "applications are those of every organization the user belongs to" do
    user = create(:user)
    acme = create(:organization)
    side = create(:organization)
    [acme, side].each { |organization| organization.memberships.create!(user: user) }
    web = create(:application, organization: acme)
    hobby = create(:application, organization: side)
    create(:application) # in an organization the user is not in

    assert_equal [web, hobby].sort_by(&:id), user.applications.order(:id).to_a
  end

  it "display_name" do
    user = build(:user, username: "https://github.com/username")

    assert_equal "username", user.display_name

    user.username = nil
    user.name = "Nick"

    assert_equal "Nick", user.display_name
  end

  it "github_user?" do
    user = build(:user, username: "https://gitlab.com/nick")
    assert_not user.github_user?

    user.username = "https://github.com/nick"
    assert user.github_user?
  end

  it "github_username" do
    user = build(:user, username: "https://gitlab.com/nick")

    assert_not user.github_username

    user.username = "https://github.com/nick"

    assert_equal "nick", user.github_username
  end

  describe "lookup_performer" do
    let(:organization) { create(:organization) }

    it "with an unknown user" do
      user = build(:user)

      lookup = User.lookup_performer(organization.id, user.username)
      name = user.username.split("/").last

      assert_equal name, lookup
    end

    it "with a known email user" do
      user = build(:user)
      organization.users << user

      lookup = User.lookup_performer(organization.id, user.email)

      assert_equal user.display_name, lookup
    end

    it "with a known username" do
      user = build(:user, username: "https://github.com/username")
      organization.users << user

      lookup = User.lookup_performer(organization.id, user.username)

      assert_equal user.display_name, lookup
    end
  end

  describe "populate_avatar_url" do
    it "with github username" do
      user = build(
        :user,
        username: "https://github.com/nick"
      )

      stub_request(:get, "https://api.github.com/users/nick")
        .to_return(
          body: {avatar_url: "https://avatars.githubusercontent.com/u/17698?v=4"}.to_json
        )

      user.populate_avatar_url
      user.reload

      assert_equal "https://avatars.githubusercontent.com/u/17698?v=4&s=100", user.avatar_url
    end
  end
end
