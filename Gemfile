# frozen_string_literal: true

# cooldown: ignore gem versions published less than a week ago, so a yanked or
# compromised release has time to surface before we resolve onto it. Versions
# already in Gemfile.lock are exempt. Pass `--cooldown 0` to bypass.
source "https://rubygems.org", cooldown: 7

ruby file: ".ruby-version"

# Core
gem "bcrypt", "~> 3.1.22"
gem "bootsnap", require: false
gem "dotenv"
gem "mysql2", "~> 0.5.7"
gem "openssl"
gem "puma", ">= 5.0"
gem "rails", "~> 8.1.4"

# Assets
gem "importmap-rails"
gem "propshaft"
gem "stimulus-rails"
gem "turbo-rails"

# 3rd Party
gem "ahoy_matey"
gem "blazer"
gem "buttondown", "~> 0.3.0"
gem "faraday" # Already required by oauth2 and github_api but using it directly
gem "faraday-retry"
gem "honeybadger"
gem "mjml-rails"
gem "mrml"
gem "oauth2"
gem "octokit"
gem "postmark-rails"
gem "scout_apm"
gem "stripe"

# Jobs/Cable
gem "mission_control-jobs"
gem "solid_cable"
gem "solid_queue"

# Misc.
gem "jbuilder"
gem "sshkey"
gem "tty-command"
gem "validate_url"

group :development, :test do
  gem "brakeman"
  gem "bullet"
  gem "bundle-audit"
  gem "debug", platforms: %i[mri windows]
  gem "factory_bot_rails"
  gem "pry"

  # Lint. RuboCop directly — no omakase.
  gem "rubocop", require: false
  gem "rubocop-performance", require: false
  gem "rubocop-rails", require: false

  # Test coverage.
  gem "simplecov", require: false

  # Flags methods and classes changed without tests [https://github.com/grodowski/undercover]
  gem "undercover", require: false

  # Executable architecture rules [https://archspecrb.dev]
  gem "archspec", require: false
end

group :development do
  gem "guard"
  gem "guard-minitest"
  gem "guard-rubocop"
  gem "hotwire-livereload"
  gem "letter_opener"
  gem "reactionview"
  gem "web-console"
end

group :test do
  gem "capybara"
  gem "launchy"
  gem "minitest-spec-rails"
  gem "mocha"
  gem "selenium-webdriver"
  gem "webmock"
end
