# frozen_string_literal: true

FactoryBot.define do
  factory :channel do
    channel_type { :slack }
    events { %w[event1 event2] }
    application
  end
end
