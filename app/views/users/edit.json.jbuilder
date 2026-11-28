json.user do
  json.extract! @user, :id, :name, :email
  json.display_name @user.display_name
end

json.organizations @organizations do |organization|
  json.extract! organization, :id, :name
  json.active_subscription organization.active_subscription?
  json.admin organization.admin?(@user)
end

# Where to subscribe, for clients that require a subscription, such as the
# hosted MCP server. Not billing_setup_url: #setup redirects organizations on
# trial back to the dashboard.
json.billing_url billing_checkout_url
