# frozen_string_literal: true

FactoryBot.define do
  factory :invite_link do
    role { :user }
    organization
  end
end
