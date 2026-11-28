# frozen_string_literal: true

FactoryBot.define do
  factory :membership do
    user
    role { :user }
    organization
  end
end
