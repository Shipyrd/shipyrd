require "test_helper"
require "capybara/minitest"
require "helpers/system_auth"

SimpleCov.command_name "System"

WebMock.allow_net_connect!

Capybara.disable_animation = true
Capybara.default_max_wait_time = 5
Capybara.server = :puma, {Silent: true}

# Chrome 158 stopped accepting "*" as an origin for the CDP command
# Storage.clearDataForOrigin, which Capybara calls unconditionally at the end of
# ChromeDriver#reset!. Every system test then errors in teardown with
# "invalid argument: * is not a valid URL", whatever it asserts.
#
# teamcapybara/capybara#2865, with fixes open in #2867 and #2868. Neither is
# merged and 3.40.0 is still the latest release, so there is no version to
# upgrade to. This mirrors #2868's approach and lifts itself as soon as a
# release carries the fix.
#
# Cookies still get cleared -- via Network.clearBrowserCookies, which Chrome 158
# does accept -- and the remaining storage types against the app server's real
# origin, which it also accepts. So reset! keeps clearing what it used to.
if Gem.loaded_specs["capybara"].version <= Gem::Version.new("3.40.0")
  module ClearStorageWithoutWildcardOrigin
    private

    def execute_cdp(cmd, params = {})
      return super unless cmd == "Storage.clearDataForOrigin" && params[:origin] == "*"

      types = params[:storageTypes].to_s.split(",")
      super("Network.clearBrowserCookies") if types.delete("cookies")

      origin = Capybara.current_session.server&.base_url
      super(cmd, params.merge(origin: origin, storageTypes: types.join(","))) if origin && types.any?
    end
  end

  Capybara::Selenium::Driver::ChromeDriver.prepend(ClearStorageWithoutWildcardOrigin)
end

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome
end
