json.extract! application, :id, :name, :slug, :repository_url, :created_at, :updated_at
json.display_name application.display_name
json.setup_url setup_application_url(application, organization_id: application.organization_id)

json.organization do
  json.extract! application.organization, :id, :name
end

json.destinations application.destination_names

json.destination_states application.destinations.order(:name).includes(:locker).uniq(&:name),
  partial: "destinations/destination", as: :destination
