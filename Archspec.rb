architecture :rails

component :url_safety, in: "lib/url_safety.rb"
url_safety.cannot_use :models, :controllers, :helpers,
  because: "it guards outbound requests for its own callers, so it calls nothing back"
