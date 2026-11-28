# frozen_string_literal: true

Stripe.api_key = ENV["SHIPYRD_STRIPE_SECRET_KEY"] if ENV["SHIPYRD_STRIPE_SECRET_KEY"].present?
