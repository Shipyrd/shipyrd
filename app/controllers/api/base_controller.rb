# Base class for the JSON API the hosted MCP server talks to. Everything
# browser-facing inherits ApplicationController directly instead.
class Api::BaseController < ApplicationController
  before_action :ensure_json_format

  private

  # The paid-feature gate. A trial does not satisfy it: billing_checkout_url, not
  # billing_setup_url, because #setup redirects organizations on trial back to the
  # dashboard.
  def render_subscription_required
    render json: {
      error: "An active Shipyrd subscription is required.",
      billing_url: billing_checkout_url
    }, status: :payment_required
  end

  # The routes under this namespace default to JSON, so this only fires for a
  # client that asks for something else outright.
  def ensure_json_format
    return if request.format.json?

    render json: {error: "Only JSON format is supported"}, status: :not_acceptable
  end
end
