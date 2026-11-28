# frozen_string_literal: true

require "application_system_test_case"

module Incoming
  class AppsignalTest < ApplicationSystemTestCase
    setup do
      @application = create(:application)
      @organization = @application.organization
      @user = create(:user)
      @organization.memberships.create(user: @user)

      sign_in_as(@user.email, @user.password)
    end

    test "setting up an appsignal incoming webhook" do
      visit setup_application_path(@application)

      click_on "AppSignal"

      assert_text "How to setup AppSignal with Shipyrd"

      click_on "Connect Appsignal"

      assert_text "Incoming webhook was successfully created"
      assert_text "Disconnect"

      accept_confirm do
        click_on "Disconnect"
      end

      assert_text "Incoming webhook was successfully destroyed"
      assert_no_text "Disconnect"
    end
  end
end
