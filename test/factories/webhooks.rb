# frozen_string_literal: true

FactoryBot.define do
  factory :webhook do
    user
    application
    url { "https://hook.example.com" }
  end
end
