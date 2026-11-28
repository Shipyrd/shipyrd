# frozen_string_literal: true

# Architecture rules, checked by bin/ci. See https://archspecrb.dev
#
# The :rails preset keeps models, jobs and lib code off the controller stack — no
# controller or helper constants, and no render / redirect_to / params / session /
# cookies / flash outside controllers.
architecture :rails

# UrlSafety guards outbound requests on behalf of its callers — models, jobs and
# the webhook controllers all run a URL past it before fetching. Depending on any
# of them would make that a cycle, so it stays a leaf.
#
# Slack is deliberately *not* a component here: Slack::StatusBlocks builds the
# block payload a controller renders back to Slack, so controllers referencing it
# is the design, not a leak.
component :url_safety, in: "lib/url_safety.rb"
url_safety.cannot_use :models, :controllers, :helpers,
  because: "it guards outbound requests for its own callers, so it calls nothing back"
