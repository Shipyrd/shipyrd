ENV["RAILS_ENV"] ||= "test"
ENV["SHIPYRD_HOST"] = "shipyrd.test"
ENV["SHIPYRD_HOOKS_HOST"] = "hooks.shipyrd.test"
ENV["SHIPYRD_BADGE_HOST"] = "badge.test"

require "simplecov"
require "undercover/simplecov_formatter"

SimpleCov.formatters = [
  SimpleCov::Formatter::HTMLFormatter,
  Undercover::UndercoverSimplecovFormatter
]

SimpleCov.start "rails" do
  enable_coverage :branch

  cover "{app,lib}/**/*.rb"
end

SimpleCov.command_name "Unit"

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

    parallelize_setup do |worker|
      SimpleCov.command_name "#{SimpleCov.command_name}-#{worker}"
    end

    parallelize_teardown do |_worker|
      SimpleCov.result
    end
  end
end
