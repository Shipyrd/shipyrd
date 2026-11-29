json.application do
  json.extract! @application, :id, :name, :slug
  json.display_name @application.display_name
end

json.destination @destination.display_name

json.deploys @deploys do |deploy|
  json.extract! deploy, :id, :version, :status, :performer, :recorded_at, :commit_message,
    :runtime, :command, :subcommand, :role, :service_version
  json.compare_url deploy.compare_url
end

json.next_before @next_before
