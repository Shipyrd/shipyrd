# frozen_string_literal: true

ENV["RAILS_ENV"] ||= "test"
ENV["SHIPYRD_HOST"] = "shipyrd.test"
ENV["SHIPYRD_HOOKS_HOST"] = "hooks.shipyrd.test"
ENV["SHIPYRD_BADGE_HOST"] = "badge.test"

# Coverage has to start before the app is loaded, or anything required during boot
# counts as already executed.
require "simplecov"
require "undercover/simplecov_formatter"

SimpleCov.formatters = [
  SimpleCov::Formatter::HTMLFormatter,
  Undercover::UndercoverSimplecovFormatter
]

SimpleCov.start "rails" do
  # undercover reports uncovered branches, not just uncovered lines.
  enable_coverage :branch

  # Without this the denominator only counts files a test happened to load, so a
  # class with no tests at all reads as covered by being absent.
  cover "{app,lib}/**/*.rb"
end

require_relative "../config/environment"
require "rails/test_help"
require "webmock/minitest"
require "factory_bot_rails"
include FactoryBot::Syntax::Methods # rubocop:disable Style/MixinUsage

require "mocha/minitest"

Minitest.load_plugins

module ActiveSupport
  class TestCase
    parallelize(workers: :number_of_processors)

    # Each worker is a separate process, so it needs its own command name;
    # SimpleCov merges the per-worker results on the way out.
    parallelize_setup do |worker|
      SimpleCov.command_name "#{SimpleCov.command_name}-#{worker}"
    end

    parallelize_teardown do |_worker|
      SimpleCov.result
    end
  end
end
