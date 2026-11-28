# frozen_string_literal: true

FactoryBot.define do
  factory :oauth_token do
    application
    user
  end
end
